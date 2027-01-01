# gpgme-cmake-example

A cross-platform CMake example demonstrating C++ OpenPGP operations with **GPGME** (`Gpg4win` / `libgpgme`) and **RNP** (`rnpgp`). Originally built as the core library powering `pass-simple`.

---

## Prerequisites & Setup

### Windows

Install [Gpg4win](https://gpg4win.org) (v5.0+ recommended) to the default location if you want the GPGME backend alongside RNP (`RnpCore` is downloaded automatically via CMake).

#### Pre-Flight Check

Run the following PowerShell snippet to verify that the required Gpg4win x64 C DLLs, headers, and `gpg.exe` are present:

```powershell
isArm64 = env:PROCESSOR_ARCHITECTURE -eq "ARM64"

\$requiredItems = @(
    @{ Name = "libgpgme DLL";     Paths = @("C:\Program Files\Gpg4win\bin\libgpgme-*.dll", "C:\Program Files\Gpg4win\bin\libgpgme6-*.dll") },
    @{ Name = "libgpg-error DLL"; Paths = @("C:\Program Files\Gpg4win\bin\libgpg-error-*.dll", "C:\Program Files\Gpg4win\bin\libgpg-error6-*.dll") },
    @{ Name = "libassuan DLL";    Paths = @("C:\Program Files\Gpg4win\bin\libassuan-*.dll", "C:\Program Files\Gpg4win\bin\libassuan6-*.dll") },
    @{ Name = "gpgme.h";          Paths = @("C:\Program Files\Gpg4win\include\gpgme.h") },
    @{ Name = "gpg-error.h";      Paths = @("C:\Program Files\Gpg4win\include\gpg-error.h") },
    @{ Name = "gpg.exe";          Paths = @("C:\Program Files\GnuPG\bin\gpg.exe", "C:\Program Files\Gpg4win\bin\gpg.exe", "C:\Program Files (x86)\GnuPG\bin\gpg.exe") }
)

missing = requiredItems | Where-Object {
    -not (\(_.Paths \vert{} Where-Object { Test-Path\)_ })
}

if (\$missing.Count -eq 0) {
    archNote = if (isArm64) { " (running on ARM64 host via x64 emulation)" } else { "" }
    Write-Host "OK - All required Gpg4win x64 C DLLs and headers found!\$archNote" -ForegroundColor Green
} elseif (\$isArm64) {
    Write-Host "OK (ARM64 Detected) - Gpg4win x64 files were not found, which is optional on ARM64. You can still build and use the rnpgp backend!" -ForegroundColor Cyan
} else {
    Write-Host "Error: Missing Gpg4win x64 files. Are you sure you installed Gpg4win 5.0+ (x64) to the default location?" -ForegroundColor Red
    \$missing | ForEach-Object { Write-Host "  Missing: (_.Name) (checked: (_.Paths -join ', '))" -ForegroundColor Yellow }
}
```

> **Note:** On Windows with MSVC, CMake automatically generates `.lib` import libraries from the Gpg4win DLLs using `dumpbin` and `lib.exe`. Make sure you select an `x64` (`amd64`) kit even if developing on an ARM64 Windows machine.

---

### macOS

Install the required dependencies using [Homebrew](https://brew.sh) and configure `pinentry-mac`:

```bash
brew install gnu-getopt gnupg qrencode gpgme libgpg-error pinentry-mac
echo "pinentry-program \$(brew --prefix)/bin/pinentry-mac" >> ~/.gnupg/gpg-agent.conf
gpgconf --kill gpg-agent
```

If you are also building the standalone binary/bindings (not just the static library), install `pybind11`:

```bash
brew install pybind11
```

---

## Building with CMake

```bash
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
```

---

## Usage Examples

### 1. Listing Keys, Encrypting, and Decrypting (`GpgFactory`)

```cpp
#include <iostream>
#include "GpgFactory.h"

void testLibrary() {
    GpgFactory g{};
    g.initPgpFactory();
    g.setArmor(true);
    // g.setTextmode(true);

    // List available keys
    for (const auto& r : g.listKeys()) {
        std::cout << "Found key: " << r.getKeyStr() << "\n";
    }

    // Set signing identity
    g.setCtxSigners({"shemeshg"});

    // Encrypt and sign a file
    PgpmeDataRII ein{"/path/to/plain.txt", FROM_FILENAME};
    PgpmeDataRII eout{"/path/to/encrypted.gpg", TO_FILENAME};
    g.encryptSign(ein, eout, {"shemeshg"}, false);

    // Decrypt and validate signature
    PgpmeDataRII din{"/path/to/encrypted.gpg", FROM_FILENAME};
    PgpmeDataRII dout{"/path/to/decrypted.txt", TO_FILENAME};
    g.decryptValidate(din, dout, false);
    dout.PrintStdout();
}
```

### 2. Key Management (Import, Export, and Trust)

```cpp
void testKeyManagement() {
    GpgFactory g{};
    g.initPgpFactory();
    g.setArmor(true);

    // Export, import, and trust public keys
    g.exportPublicKey("shemeshg", "/path/to/exported_key.asc");
    g.importPublicKey("/path/to/key_to_import.asc", true);
    g.trustPublicKey("0441AFD40FEDEBC0A6C7B5775FA1A6B237A59E25");
}
```

### 3. Working with a `password-store` (`PassHelper` & `GpgIdManage`)

```cpp
#include <iostream>
#include <memory>
#include "PassHelper.h"
#include "GpgIdManage.h"

void testPasswordStore() {
    PassHelper ph{};
    const std::string storeRoot = "/path/to/.password-store";

    // Decrypt a single password file
    std::unique_ptr<PassFile> pf = ph.getPassFile(storeRoot + "/courses.md.gpg");
    if (pf->isGpgFile()) {
        try {
            pf->decrypt();
            std::cout << pf->getDecrypted() << "\nSIGNED BY:\n"
                      << pf->getDecryptedSignedBy() << "\n";
        } catch (...) {
            std::cerr << "Decryption failed.\n";
        }
    }

    // Search store contents and locate nearest .gpg-id or .git directory
    ph.searchDown(storeRoot, ".*ME.*", ".*hebrew.*");
    std::cout << "Nearest .gpg-id: " << ph.getNearestGpgId(storeRoot + "/develop/koko", storeRoot) << "\n";
    std::cout << "Nearest .git: " << ph.getNearestGit("", storeRoot) << "\n";

    // Batch decrypt entire store to a target folder
    ph.decryptFolderToFolder(storeRoot, "/path/to/output_folder");

    // Manage .gpg-id and .gpg-pub-keys folders
    GpgIdManage gpgIdManage{};
    gpgIdManage.init(storeRoot + "/develop/koko/readme.gpg", storeRoot, &ph);
    gpgIdManage.importAllGpgPubKeysFolder();
    gpgIdManage.saveBackGpgIdFile();
    gpgIdManage.exportGpgIdToGpgPubKeysFolder();
    gpgIdManage.reEncryptStoreFolder();
}
```

### 4. Watching and Editing Temporary Files

```cpp
#include <cstdio>
#include "WatchWaitAndNoneWaitRunCmd.h"

void testEditFile() {
    WatchWaitAndNoneWaitRunCmd c;
    c.addWithOutWait("unique-identifier", "filename.txt", "/path/to/tmp");
    std::getchar();
    c.closeWithoutWaitItem("unique-identifier");
}
```

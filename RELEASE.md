# Unstoppable Wallet Release

This document describes the release process for `Unstoppable` app.

### 1. Prepare dependent libraries

#### 1.1. Update Checkpoints

Update `Checkpoints` package in order to apply latest checkpoints for `Bitcoin`, `BitcoinCash`, `Litecoin` and `Dash` blockchains.

#### 1.2. Update Coins Dump

Update `MarketKit.Swift` package in order to sync the latest state of backend.

### 2. Transfer Code to Production Branch

Merge `develop` branch into `master` branch. After this `Github Actions` will build release version and upload it to `TestFlight`. The dSYMs of each TestFlight build are kept in the draft release `dSYMs <version>` (tag name `dsyms-<version>`, which is not pushed as a git tag while the release stays a draft; one asset per build number) and, for 90 days, as an artifact of the workflow run; do not publish that draft.

### 3. Prepare New Development Branch

* Increase app version in project
* Update all packages to latest versions and apply any changes if required

### 5. Prepare Release in GitHub Repository

* Create tag for current version
* Create `Release` and add changelog
* Attach `ipa` file to release

# ESP IDF Size-Delta Action

Github action for computing FLASH and D/IRAM deltas between versions for
commenting on PRs and releases.

This repository provides a reusable action for computing changes between builds
(e.g. for PRs and releases) of your flash and D/IRAM usage for esp-idf projects.

It can calculate and post size delta tables on both `pull requests` as well as `releases`:

<!-- markdown-toc start - Don't edit this section. Run M-x markdown-toc-refresh-toc -->
**Table of Contents**

- [ESP IDF Size-Delta Action](#esp-idf-size-delta-action)
  - [About](#about)
    - [Example Output on PR](#example-output-on-pr)
    - [Example Output on Release](#example-output-on-release)
  - [Using This Action](#using-this-action)
    - [For Pull Requests](#for-pull-requests)
    - [For Size-Only Reports (No Base Comparison)](#for-size-only-reports-no-base-comparison)
    - [For Releases](#for-releases)
    - [How the Base Sizes Are Found](#how-the-base-sizes-are-found)
    - [Inputs ](#inputs)

<!-- markdown-toc end -->

## About

The output of this action is a comment on the PR or release showing the changes
in flash and D/IRAM usage between the current build and the target branch (for
PRs) or previous release (for releases).

It reads the sizes `idf.py size` reports (`--format json2`) into a simple
`.json` summary, then runs a Python script to compute the deltas and format them
into a markdown table.

It builds as little as it can:
- the head's sizes come from your own build step (`head_size_json`), so the
  action does not build it again;
- the base's sizes come from the build of the base commit that already ran on
  your default branch (or for your previous release), which saved them with
  `record: true`. The base is built only when no such record exists.

The primary use case for this action is to be run on pull requests and releases,
so that the size changes will be automatically computed and added to the PR or
release notes for ease of use.

For an example repository which uses this action, see
[esp-cpp/template](https://github.com/esp-cpp/template):
- [esp-cpp/template build.yml](https://github.com/esp-cpp/template/blob/main/.github/workflows/build.yml) - uses this action on pull requests 
- [esp-cpp/template package_main.yml](https://github.com/esp-cpp/template/blob/main/.github/workflows/package_main.yml) - uses this action on releases

### Example Output on PR

<img width="1023" height="542" alt="CleanShot 2025-10-01 at 09 29 57" src="https://github.com/user-attachments/assets/8f39f662-c801-4e73-bed0-a09698b2f39f" />

### Example Output on Release

<img width="1317" height="608" alt="CleanShot 2025-10-01 at 10 00 06" src="https://github.com/user-attachments/assets/a2e63fa2-75d1-40e6-a733-54bfae51c2a1" />

## Using This Action

You can use this action in your GitHub workflows. Below are example workflows
for pull requests and releases. The fastest setup has two parts:

1. the workflow that builds your default branch and your releases saves each
   commit's sizes (`record: true`);
2. every workflow passes the sizes from its own build (`head_size_json`), so
   the action builds nothing it does not have to.

Both are optional: without them the action checks out and builds the head and
the base itself, as before.

### For Pull Requests

This action can be used to compute the flash and D/IRAM size changes for pull
requests. It will compare the current branch (the PR branch) against the target
branch (e.g. `main` or `develop`).

Add `idf.py size --format json2 --output-file build/idf_size.json` to your build
command and pass that file as `head_size_json`. The base's sizes are then looked
up from the record your default branch's build saved for the PR's base commit;
see [How the Base Sizes Are Found](#how-the-base-sizes-are-found).

Here is an example workflow for pull requests:

```yaml
name: Build and Compute Size Delta (PR)
on: [pull_request]

jobs:
  build:
    name: Build the project
    permissions:
      contents: read
      actions: read # to find the sizes recorded for the base commit
      issues: write # to post PR comments
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v5

    - name: Build the code
      uses: espressif/esp-idf-ci-action@v1
      with:
        esp_idf_version: v5.5
        target: esp32s3
        path: '.'
        # the second command saves the sizes this action reports
        command: 'idf.py build && idf.py size --format json2 --output-file build/idf_size.json'

    - name: Determine Size Delta
      uses: esp-cpp/esp-idf-size-delta@v1
      with:
        app_name: "My ESP-IDF App"
        app_path: "."
        idf_target: esp32s3
        idf_version: v5.5
        idf_component_manager: "1" # enable component manager
        head_size_json: build/idf_size.json # sizes from the build above
        flash_total_override: 1500000 # optional, number of bytes for app partition in flash for percentage calculation
```

### For Size-Only Reports (No Base Comparison)

You can also use this action to generate a size report without comparing against a base reference. This is useful for standalone builds or when you only want to see the current size state without deltas.

Simply omit the `base_ref` input or set it to an empty string. On a push, this
is also where to record the sizes (`record: true`) that later pull requests use
as their base:

```yaml
name: Build Main
on:
  push:
    branches: [main]

jobs:
  build:
    name: Build and report size
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v5

    - name: Build the code
      uses: espressif/esp-idf-ci-action@v1
      with:
        esp_idf_version: v5.5
        target: esp32s3
        path: '.'
        command: 'idf.py build && idf.py size --format json2 --output-file build/idf_size.json'

    - name: Show Size Report
      uses: esp-cpp/esp-idf-size-delta@v1
      with:
        app_name: "My ESP-IDF App"
        app_path: "."
        idf_target: esp32s3
        idf_version: v5.5
        head_size_json: build/idf_size.json
        record: true # save this commit's sizes for later pull requests
```

This will generate a simpler table showing only the current size metrics without base/delta columns.

### For Releases

This action can also be used to compute the flash and D/IRAM size changes for
releases. When used on release events, it will automatically compare against the 
previous tag chronologically. If no previous tag exists, it will show a size-only 
report without comparison.

With `record: true`, the release's sizes are also attached to it as a release
asset (`esp-idf-size-<app>-<target>.json`), which the next release uses as its
base however long ago this one was.

```yaml
name: Build and Compute Size Delta (Release)
on:
  release:
    types: [published]
jobs:
  build:
    name: Compute Size Delta for Release
    runs-on: ubuntu-latest
    permissions:
      contents: write # to allow updating release notes and attaching the sizes
      actions: read
    steps:
    - uses: actions/checkout@v5
      with:
        fetch-depth: 0 # tags, to find the previous release

    - name: Build the code
      uses: espressif/esp-idf-ci-action@v1
      with:
        esp_idf_version: v5.5
        target: esp32s3
        path: '.'
        command: 'idf.py build && idf.py size --format json2 --output-file build/idf_size.json'

    - name: Determine Size Delta
      uses: esp-cpp/esp-idf-size-delta@v1
      with:
        app_name: "My ESP-IDF App"
        app_path: "."
        idf_target: esp32s3
        idf_version: v5.5
        idf_component_manager: "1" # enable component manager
        head_size_json: build/idf_size.json
        record: true
        # base_ref and head_name are automatically detected for releases
        flash_total_override: 1500000 # optional, number of bytes for app partition in flash for percentage calculation
```

**Note:** The action will automatically:
- Find the previous tag chronologically when processing a release
- Use that tag as the base reference for comparison  
- Set the base column name to the actual tag name (e.g., "v1.0.0") for clear labeling
- Set the head column name to the current release tag (e.g., "v1.1.0") for clear labeling
- Fall back to a size-only report if it's the first release (no previous tags)

### How the Base Sizes Are Found

With `record: true`, the action saves the head's size summary:
- as an artifact named `esp-idf-size-<app>-<target>` (`<app>` is `app_name` in
  lower case, with dashes), kept `record_retention_days` days (90 by default);
- on a published release, also as the release asset
  `esp-idf-size-<app>-<target>.json`, kept as long as the release.

When it needs the base's sizes (with `base_lookup`, on by default), it tries:
1. for a release, the previous release's asset;
2. the newest unexpired artifact of that name from a run of this repository
   (not of a fork) whose commit is the base commit: for a pull request, the
   PR's base commit.

Only when neither exists, for example when the default branch's build for that
commit has not finished yet or older than the retention, does it check out and
build the base. A line under the table says which it was.

A base found this way was built with the ESP-IDF version its own workflow used.
A pull request that changes the ESP-IDF version therefore shows that change's
effect on the sizes too, and a base that does not build with the new version no
longer stops the report.

If your build uses a command other than `idf.py build` (an sdkconfig variant,
a project built first), pass it as `build_command` too, so that a base the
action has to build is the same configuration as your head. Record and report
one configuration per `app_name` and target: they name the recorded sizes. If
you report several configurations of one app, give each its own `app_name`.

Looking up artifacts needs the `actions: read` permission. If the workflow does
not grant it, the lookup fails and the base is built.

### Inputs 

```yaml
inputs:
  app_name:
    description: 'Name of the ESP-IDF app (for reporting)'
    required: true
  app_path:
    description: 'Relative path to the ESP-IDF app (contains CMakeLists.txt)'
    required: true
  idf_version:
    description: 'ESP-IDF version to setup'
    required: false
    default: 'v5.5'
  idf_target:
    description: 'ESP-IDF target (defaults to IDF_TARGET env var or "esp32")'
    required: false
  idf_component_manager:
    description: 'IDF_COMPONENT_MANAGER for the builds this action runs ("0" to disable)'
    required: false
    default: '1'
  head_name:
    description: 'Name of the head app (for reporting, defaults to "PR")'
    required: false
    default: 'PR'
  base_name:
    description: 'Name of the base app (for reporting, defaults to "Base")'
    required: false
    default: 'Base'
  base_ref:
    description: 'Git ref/sha to use as base for delta (optional - auto-detected for PRs and releases, or omit for size-only report)'
    required: false
  post_comment:
    description: 'Whether to post a PR comment (true/false)'
    required: false
    default: 'true'
  flash_total_override:
    description: 'Override total FLASH bytes for percentage (optional)'
    required: false
    default: ''
  github_token:
    description: 'GitHub token'
    required: false
    default: ${{ github.token }}
  checkout_token:
    description: 'Token to use for checkout actions (defaults to GITHUB_TOKEN)'
    required: false
    default: ''
  build_command:
    description: >-
      Command for the builds this action runs itself (the head without
      head_size_json, and the base when it has no recorded sizes). Pass the same
      command as the caller's build, e.g.
      `idf.py -DSDKCONFIG_DEFAULTS="sdkconfig.defaults;sdkconfig.defaults.board" build`,
      so both sides of the delta are the same configuration.
    required: false
    default: 'idf.py build'
  head_size_json:
    description: >-
      Path, relative to the workspace, to the output of
      `idf.py size --format json2 --output-file <path>` from the caller's own build of
      this commit. When set, the action does not check out or build the head again.
    required: false
    default: ''
  record:
    description: >-
      Save this commit's sizes ("true"/"false") so later runs can use them as their
      base: an artifact, and on a published release also a release asset. Use it in
      the workflow that builds the default branch and releases.
    required: false
    default: 'false'
  record_retention_days:
    description: 'Retention of the recorded artifact, in days (0 = the repository setting)'
    required: false
    default: '90'
  base_lookup:
    description: >-
      Look for sizes recorded for the base before building it ("true"/"false").
      Needs the actions: read permission; when nothing is found the base is built.
    required: false
    default: 'true'

outputs:
  markdown:
    description: 'Markdown report for this app'
    value: ${{ steps.mkdown.outputs.markdown }}
```

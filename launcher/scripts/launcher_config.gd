class_name LauncherConfig
extends RefCounted
## Static configuration of the launcher. Bump LAUNCHER_VERSION on every launcher change.

const LAUNCHER_VERSION: String = "1.1.0"
const USER_AGENT: String = "eva-creator-launcher"
const RELEASES_API_URL: String = "https://api.github.com/repos/Breakdown08/eva-creator/releases"
const RELEASES_PAGE_URL: String = "https://github.com/Breakdown08/eva-creator/releases"
const ACCEPT_API: String = "application/vnd.github+json"
const ACCEPT_BINARY: String = "application/octet-stream"

const META_ASSET: String = "release-meta.json"
const SUMS_ASSET: String = "SHA256SUMS"
const SUPPORTED_SCHEMA_VERSION: int = 1

const CHANNEL_STABLE: String = "stable"
const CHANNEL_DEV: String = "dev"

const KIND_PCK: String = "pck"
const KIND_FULL: String = "full"

const PLATFORM_LINUX: String = "linux"
const PLATFORM_WINDOWS: String = "windows"

const STATE_FILE: String = "state.json"
const VERSIONS_DIR: String = "versions"
const DOWNLOAD_DIR: String = ".download"
const STAGING_PREFIX: String = ".staging-"

#!/usr/bin/env bash
# Use the R already installed on the self-hosted CI machine, so the R job does
# not reinstall it (NBA_analytics#668).
#
#   use-host-r.sh 4.5
#
# r-lib/actions/setup-r reinstalls R on every Linux run with machine-wide apt
# and dpkg calls. Two repos doing that at the same moment fail on the package
# locks. `install-r: false` is not enough: the action still asks an outside
# service to resolve the version first. So when a working R of the wanted minor
# version is found, the action is skipped and this script does the rest of its
# work: the same environment variables, library path and ~/.Rprofile. The
# library path must stay $RUNNER_TEMP/Library, because the R library cache is
# keyed on it.
#
# Writes found=true or found=false to GITHUB_OUTPUT. On any doubt it says
# found=false, changes nothing else, and the workflow runs setup-r as before.
# HOST_R_ROOT and HOST_R_OS_RELEASE exist for test-use-host-r.sh.
set -uo pipefail

want="${1:?usage: use-host-r.sh <major.minor>}"
root="${HOST_R_ROOT:-/opt/R}"
os_release="${HOST_R_OS_RELEASE:-/etc/os-release}"

fall_back() {
  echo "Not using an installed R: $1. setup-r will install R."
  # On the self-hosted machine this is not normal: it brings the machine-wide
  # package installs back, so say it where the run summary shows it.
  if [ "${RUNNER_KIND:-}" = "self-hosted" ]; then
    echo "::warning title=Installed R not used::$1. setup-r will install R with machine-wide package calls, which can collide with other jobs."
  fi
  echo "found=false" >> "$GITHUB_OUTPUT"
  exit 0
}

[ "${RUNNER_KIND:-}" = "self-hosted" ] || fall_back "this is not a self-hosted runner"
[ -n "${RUNNER_TEMP:-}" ] || fall_back "RUNNER_TEMP is not set"

# setup-r installs each version under its own folder, for example /opt/R/4.5.3.
version="$(ls -1 "$root" 2>/dev/null | grep -E "^${want//./\\.}\.[0-9]+$" | sort -V | tail -n 1)"
[ -n "$version" ] || fall_back "no R $want.x under $root"

bin="$root/$version/bin"
reported="$("$bin/Rscript" --vanilla -e 'cat(format(getRversion()))' 2>/dev/null)" ||
  fall_back "$bin/Rscript does not run"
[ "$reported" = "$version" ] || fall_back "$bin/Rscript reports version '$reported'"

codename="$(. "$os_release" 2>/dev/null && echo "${VERSION_CODENAME:-}")"
[ -n "$codename" ] || fall_back "the Linux release name is unknown"
rspm="https://packagemanager.posit.co/cran/__linux__/${codename}/latest"

mkdir -p "$RUNNER_TEMP/Library" || fall_back "cannot create the R library folder"

# All runners on the machine share one home folder, so write a temporary file
# and rename it: another job's R never reads a half-written profile.
profile="$(mktemp "$HOME/.Rprofile.XXXXXX")" || fall_back "cannot write to the home folder"
cat > "$profile" <<EOF && mv -f "$profile" "$HOME/.Rprofile" || { rm -f "$profile"; fall_back "cannot write ~/.Rprofile"; }
Sys.setenv("PKGCACHE_HTTP_VERSION" = "2")
options(
  repos = c(RSPM = "${rspm}", CRAN = "https://cran.rstudio.com"),
  Ncpus = 1,
  HTTPUserAgent = sprintf("R/%s R (%s) on GitHub Actions", getRversion(), paste(getRversion(), R.version\$platform, R.version\$arch, R.version\$os))
)
EOF

{
  echo "R_LIBS_USER=$RUNNER_TEMP/Library"
  echo "TZ=UTC"
  echo "_R_CHECK_SYSTEM_CLOCK_=FALSE"
  echo "NOT_CRAN=${NOT_CRAN:-true}"
  echo "RSPM=$rspm"
  echo "RENV_CONFIG_REPOS_OVERRIDE=$rspm"
} >> "$GITHUB_ENV"
echo "$bin" >> "$GITHUB_PATH"
echo "found=true" >> "$GITHUB_OUTPUT"
echo "Using the installed R $version in $bin; no system packages were touched."

#!/usr/bin/env bash

#
# Create a RHEL 10 WSL development environment.
#
# Locally build the project Dockerfile image, export the container, and import
# into WSL.
#
# Writes WSL output to "$HOME/work/env/<iamge-name>". Modify this location
# by specifying the `--wsl-output` argument.
#

set -eu -o pipefail

# Initialize configuration
dryrun=false
image_name="wsl/personal/rhel10/dev"
image_only=false
enable_k8s=false
wsl_output=""
no_cache=""
verbose=true

# Print usage statement and exit
usage() {
>&2 cat << EOF

Usage: $0 [OPTIONS]

Options:
 --image      The container image name use
              Defaults to '$image_name'
 --wsl-output Set the WSL output location
              Defaults to '$HOME/work/env/<image_name>'
 --k8s        Enable k8s install. Disabled by default.
 --image-only Build docker image and exit
 --no-cache   Pass to docker build to disable cache
 -q, --quiet  Suppress informational output
 -d, --dryrun print commands without executing
 -h, --help   display this help

EOF
exit 1
}

# Process command line args
args=$(getopt -a -o qdh --long image:,wsl-output:,k8s,image-only,no-cache,quiet,dryrun,help -- "$@")
if [[ $? != 0 ]]; then
  usage
fi

eval set -- "${args}"

while :
do
  case $1 in
    --image)
      image_name=$2; shift 2;;
    --wsl-output)
      wsl_output=$2; shift 2;;
    --k8s)
      enable_k8s=true; shift;;
    --image-only)
      image_only=true; shift;;
    --no-cache)
      no_cache="--no-cache"; shift;;
    -q | --quiet)
      verbose=false; shift;;
    -d | --dryrun)
      dryrun=true; shift;;
    -h | --help)
      usage;;
    # end of arguments
    --)
      shift; break;;
    *)
      >&2 printf "Unsupported option: %s\n" "$1"
      usage;;
  esac
done

# Log function writes all arguments to stderr ending with a newline.
log() {
  if $verbose; then
    printf "[%s] " "$(date +'%Y-%m-%d %H:%M:%S')"
    printf "%b " "$@" >&2
    printf "\n" >&2
  fi
}

# Log arguments if dryrun is enabled, otherwise execute the arguments.
dryrun() {
  if $dryrun; then
    log "dryrun:" "$@"
  else
    "$@"
  fi
}

# This script does not support any non-flag arguments.
if [[ $# != 0 ]]; then
  log Unsupported non-flag argument
  usage
fi

if [ -z "$wsl_output" ]; then
  wsl_output="$HOME/work/env"
  [[ "$image_name" != *"wsl"* ]] && wsl_output=$wsl_output/wsl
  wsl_output="$wsl_output/$image_name"
fi

# Check if running from windows
is_msys=false
case "$OSTYPE" in
  msys*|cygwin*)
    is_msys=true
    export DOCKER_CLI_HINTS=false
  ;;
esac

# Log runtime configuration
log Configuration:
log " image_name=$image_name"
log " wsl_output=$wsl_output"
log " enable_k8s=$enable_k8s"
log " image_only=$image_only"
log " no_cache=$no_cache"
log " verbose=$verbose"
log " dryrun=$dryrun"
log " is_msys=$is_msys"

build_target="build-env"
if $enable_k8s; then
  build_target="k8s-env"
fi

log Run the script from the project root
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd -P)
project_dir=$(cd "$script_dir/../../.." &> /dev/null && pwd -P)
pushd "$project_dir" > /dev/null

log 🔖 Use the git commit as the image tag
image_tag=$(git rev-parse --short HEAD)
log "image_tag=$image_tag"

log 🔧 Setup git config for container
user_git_config=/tmp/.gitconfig
{
  printf "[user]\n\tname = "
  git config user.name
  printf "\temail = "
  git config user.email
} >> $user_git_config
dryrun mv "$user_git_config" "$script_dir"

log ⚙️ Build the image
pushd "$script_dir" > /dev/null
dryrun docker build . \
  $no_cache \
  --build-arg BASE_REPO="registry.redhat.io" \
  --build-arg BASE_IMAGE="ubi10/ubi" \
  --build-arg BASE_TAG="10.2" \
  --build-arg USERNAME="$USERNAME" \
  --build-arg USE_SUBSCRIPTION_MANAGER="true" \
  --target "$build_target" \
  --tag "$image_name:$image_tag"

if $image_only; then
  log Exit after building image
  exit 0
fi

log Create a container from the image
dryrun docker create "$image_name:$image_tag"

log Get the created container id
container_id=0
container_id="$(dryrun docker container ls --all --quiet --filter "ancestor=$image_name:$image_tag")"
log "container_id=$container_id"

log Set temp container file location
container_file="/tmp/$image_name-$image_tag.tar"
log "container_file=$container_file"
mkdir -p $(dirname "$container_file")

log 📦 Export the container
dryrun docker export "$container_id" > "$container_file"

distro_name=$(echo "${image_name//\//-}" | sed 's/wsl-//g')
log Set distro name "$distro_name"

log Terminate WSL distro if exists
dryrun wsl --terminate $distro_name || true

log Unregister WSL distro if exists
dryrun wsl --unregister $distro_name || true

log Create wsl output directory
dryrun mkdir -p $wsl_output

log Import new container to WSL
dryrun wsl --import $distro_name "$wsl_output" "$container_file"

log Remove temporary container file
dryrun rm -f "$container_file"

log Remove container instance
dryrun docker container rm "$container_id"

log Remove temp gitconfig
dryrun rm -r "$script_dir/.gitconfig"

log ✅ Success "\n"
log Enable WSL integration in Docker Desktop settings.
log Launch your new dev env with \"wsl -d $distro_name\"

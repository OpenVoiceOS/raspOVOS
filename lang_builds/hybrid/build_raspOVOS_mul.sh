#!/bin/bash
# Exit on error
# If something goes wrong just stop.
# it allows the user to see issues at once rather than having
# scroll back and figure out what went wrong.
set -e

## Intended to run on top of the raspOVOS FULL image

: "${OVOS_USER:=ovos}"
: "${CONSTRAINTS:=https://github.com/OpenVoiceOS/OpenVoiceOS/raw/refs/heads/main/constraints-alpha.txt}"

# Activate the virtual environment
source /home/$OVOS_USER/.venvs/ovos/bin/activate
export UV_CONSTRAINT="${CONSTRAINTS:-}" PIP_CONSTRAINT="${CONSTRAINTS:-}" UV_PRERELEASE=allow

echo "Copying overlays..."
sudo cp -rv /mounted-github-repo/overlays/en/* /
sudo cp -rv /mounted-github-repo/overlays/mul/* /

echo "Downloading model2vec intent model ..."
HF_HUB_CACHE=/home/$OVOS_USER/.cache/huggingface/hub python -c "from huggingface_hub import snapshot_download; repo_id = 'OpenVoiceOS/ovos-m2v-intents-multilingual'; snapshot_download(repo_id=repo_id, allow_patterns=['int8/*']); print(f'Downloaded {repo_id}/int8')"

echo "Installing Plugins..."
# TODO: find offline multilingual model
# google is here as placeholder as we dont want to load too many piper voices into memory
uv pip install --no-progress ovos-tts-plugin-google-tx -c $CONSTRAINTS

echo "Ensuring permissions for $OVOS_USER user..."
# Replace 1000:1000 with the correct UID:GID if needed
chown -R 1000:1000 /home/$OVOS_USER

echo "Cleaning up apt packages..."
apt-get --purge autoremove -y && apt-get clean
echo "Updating build manifest..."
LANG_CODE=mul bash /mounted-github-repo/scripts/write_build_manifest.sh hybrid

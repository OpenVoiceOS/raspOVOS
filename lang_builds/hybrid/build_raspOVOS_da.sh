#!/bin/bash
# Exit on error
# If something goes wrong just stop.
# it allows the user to see issues at once rather than having
# scroll back and figure out what went wrong.
set -e

## Intended to run on top of the raspOVOS FULL image

: "${OVOS_USER:=ovos}"
: "${CONSTRAINTS:=https://github.com/OpenVoiceOS/OpenVoiceOS/raw/refs/heads/main/constraints-alpha.txt}"


# start from lite image
bash /mounted-github-repo/lang_builds/lite/build_raspOVOS_da.sh

# Activate the virtual environment
source /home/$OVOS_USER/.venvs/ovos/bin/activate
export UV_CONSTRAINT="${CONSTRAINTS:-}" PIP_CONSTRAINT="${CONSTRAINTS:-}" UV_PRERELEASE=allow

echo "Configuring for target language..."
/home/$OVOS_USER/.venvs/ovos/bin/ovos-config autoconfigure --lang da-DK --hybrid --male --platform rpi4

echo "Downloading model2vec intent model ..."
HF_HUB_CACHE=/home/$OVOS_USER/.cache/huggingface/hub python -c "from huggingface_hub import snapshot_download; repo_id = 'OpenVoiceOS/ovos-m2v-intents-multilingual'; snapshot_download(repo_id=repo_id, allow_patterns=['da/*']); print(f'Downloaded {repo_id}/da')"

# TTS engine per tier: offline keeps the Piper voice; hybrid installs what
# autoconfigure selects (phoonnx).
if [[ "${RASPOVOS_TIER:-hybrid}" == "offline" ]]; then
    echo "Installing Piper TTS..."
    uv pip install --no-progress ovos-tts-plugin-piper -c $CONSTRAINTS

    # download default piper voice for danish
    PIPER_DIR="/home/$OVOS_USER/.local/share/piper_tts"
    VOICE_URL="https://huggingface.co/rhasspy/piper-voices/resolve/main/da/da_DK/talesyntese/medium/da_DK-talesyntese-medium.onnx?download=true"
    CONFIG_URL="https://huggingface.co/rhasspy/piper-voices/resolve/main/da/da_DK/talesyntese/medium/da_DK-talesyntese-medium.onnx.json?download=true"
    mkdir -p "$PIPER_DIR"
    echo "Downloading voice from $VOICE_URL..."
    wget "$VOICE_URL" -P "$PIPER_DIR"
    wget "$CONFIG_URL" -P "$PIPER_DIR"
else
    echo "Installing phoonnx TTS plugin (selected by hybrid autoconfigure)..."
    uv pip install --no-progress phoonnx -c $CONSTRAINTS
fi

echo "Ensuring permissions for $OVOS_USER user..."
# Replace 1000:1000 with the correct UID:GID if needed
chown -R 1000:1000 /home/$OVOS_USER

echo "Updating build manifest..."
LANG_CODE=da bash /mounted-github-repo/scripts/write_build_manifest.sh hybrid

#!/bin/bash
# #1111 (ISC-1025) — LA COURBE MÉMOIRE de la diarisation sur le VPS de prod, sur un vrai fichier.
#
# À lancer SUR L'HÔTE (pas dans le conteneur : `/usr/bin/time -v` et le venv de l'hôte y sont), avec le go de
# Michael. Pour chaque durée demandée, extrait les N premières minutes du WAV (ffmpeg du conteneur), lance
# `diarize.py` (copié à côté sous `diarize-1111.py`) avec les réglages de prod, et relève le pic RSS.
# C'est la mesure qui fixe `DIARIZATION_SLICE_SECONDS` — voir `Transcription::Chain`.
#
#   scp script/transcription/diarize.py ubuntu@VPS:/opt/transcription/tmp/diarize-1111.py
#   bash vps-curve.sh /opt/transcription/tmp/audio.wav 5 10 15 20 30
set -u
R=/opt/transcription; T=$R/tmp; WAV=$1; shift
C=$(docker ps --format "{{.Names}}" | grep "^${COOLIFY_APP_UUID:?pose COOLIFY_APP_UUID}" | head -1)
for MIN in "$@"; do
  SEC=$((MIN*60))
  docker exec "$C" ffmpeg -y -loglevel error -i "$WAV" -t $SEC -c:a pcm_s16le "$T/courbe-${MIN}min.wav"
  /usr/bin/time -v nice -n 19 $R/venv.hote/bin/python $T/diarize-1111.py --wav "$T/courbe-${MIN}min.wav" \
     --segmentation $R/models/sherpa-onnx-pyannote-segmentation-3-0/model.onnx \
     --embedding $R/models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx \
     --threads 3 --cluster-threshold 0.8 --num-speakers -1 --min-embedding-seconds 1.5 \
     > "$T/courbe-${MIN}min.json" 2> "$T/courbe-${MIN}min.time"
  RC=$?
  RSS=$(grep 'Maximum resident' "$T/courbe-${MIN}min.time" | awk '{print $NF}')
  WALL=$(grep 'Elapsed' "$T/courbe-${MIN}min.time" | awk '{print $NF}')
  STATS=$($R/venv.hote/bin/python -c "import json; d=json.load(open('$T/courbe-${MIN}min.json')); print('turns=%d voices=%d' % (len(d['turns']), len(d['embeddings'])))" 2>/dev/null)
  echo "vps minutes=$MIN rc=$RC rss_kb=$RSS rss_mio=$((RSS/1024)) wall=$WALL $STATS" | tee -a "$T/courbe-1111.log"
  rm -f "$T/courbe-${MIN}min.wav"
done

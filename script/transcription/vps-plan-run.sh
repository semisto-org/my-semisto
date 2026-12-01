#!/bin/bash
# #1111 (ISC-1025) — REJOUER LE PLAN DE COUPE sur le VPS, tranche par tranche, avec le pic mémoire de CHAQUE
# diarisation (`/usr/bin/time -v`). C'est la mesure de bout en bout qui prouve le plafond sur un vrai fichier
# long, sans attendre que le code soit déployé : les bornes viennent de `Transcription::Slicing.plan`
# (calculé en local sur les silences relevés ici par `ffmpeg -af silencedetect`) et sont passées en argument.
#
#   scp script/transcription/diarize.py ubuntu@VPS:/opt/transcription/tmp/diarize-1111.py
#   bash vps-plan-run.sh /opt/transcription/tmp/audio.wav 0 906.0 1801.55 2701.55 3660.5 4500.5 5395.5 5755
set -u
R=/opt/transcription; T=$R/tmp; WAV=$1; shift
C=$(docker ps --format "{{.Names}}" | grep "^${COOLIFY_APP_UUID:?pose COOLIFY_APP_UUID}" | head -1)
BORNES=("$@"); N=$((${#BORNES[@]}-1))
echo "plan : $N tranches" | tee -a "$T/plan-1111.log"
for ((i=0; i<N; i++)); do
  DEB=${BORNES[$i]}; FIN=${BORNES[$((i+1))]}
  DUR=$(python3 -c "print(round($FIN-$DEB,3))")
  docker exec "$C" ffmpeg -y -loglevel error -i "$WAV" -ss "$DEB" -t "$DUR" -c:a pcm_s16le "$T/tranche-$i.wav"
  /usr/bin/time -v nice -n 19 $R/venv.hote/bin/python $T/diarize-1111.py --wav "$T/tranche-$i.wav" \
     --segmentation $R/models/sherpa-onnx-pyannote-segmentation-3-0/model.onnx \
     --embedding $R/models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx \
     --threads 3 --cluster-threshold 0.8 --num-speakers -1 --min-embedding-seconds 1.5 \
     > "$T/tranche-$i.json" 2> "$T/tranche-$i.time"
  RC=$?
  RSS=$(grep 'Maximum resident' "$T/tranche-$i.time" | awk '{print $NF}')
  WALL=$(grep 'Elapsed' "$T/tranche-$i.time" | awk '{print $NF}')
  STATS=$($R/venv.hote/bin/python -c "import json; d=json.load(open('$T/tranche-$i.json')); print('turns=%d voices=%d' % (len(d['turns']), len(d['embeddings'])))" 2>/dev/null)
  echo "tranche=$i debut=$DEB duree=${DUR}s rc=$RC rss_kb=$RSS rss_mio=$((RSS/1024)) wall=$WALL $STATS" | tee -a "$T/plan-1111.log"
  rm -f "$T/tranche-$i.wav"
done
echo "pic : $(grep -o 'rss_mio=[0-9]*' "$T/plan-1111.log" | cut -d= -f2 | sort -n | tail -1) Mio" | tee -a "$T/plan-1111.log"

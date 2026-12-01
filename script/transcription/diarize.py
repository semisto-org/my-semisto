#!/usr/bin/env python3
"""Diarisation + empreintes de locuteur — T7 Réunions (ISC-816/825, #997).

Lit un WAV 16 kHz mono, rend sur stdout un JSON :

    {"duration": 226.9,
     "turns": [{"start": 0.0, "end": 19.6, "speaker": "speaker_0"}, ...],
     "embeddings": {"speaker_0": [512 flottants], ...}}

Toolchain arrêtée par le spike ISC-809 (`Plans/SpikeTranscription.md`) :
sherpa-onnx 1.13.6, segmentation pyannote-segmentation-3-0, clustering
automatique (num_clusters=-1).

── 2026-09-04 — L'ENCODEUR ET LE SEUIL ONT CHANGÉ, ET C'EST MESURÉ ────────────

Michael, sur une réunion de 1 h 36 à TROIS participants : « 63 voix ont été
détectées alors que nous étions 3 ». Le spike n'avait rien vu parce qu'il avait
mesuré sur un extrait court à deux voix — « 2 locuteurs trouvés exactement »,
disait cette note. Le défaut n'apparaît qu'avec de la durée et du monde.

Deux causes, mesurées l'une après l'autre sur un même quart d'heure de cette
réunion (les parts sont des parts de PAROLE, bien plus parlantes qu'un compte) :

  encodeur eres2net zh-cn, seuil 0,5   → 17 voix   (la configuration d'avant)
  encodeur eres2net zh-cn, seuil 0,7   → 10 voix
  encodeur eres2net zh-cn, seuil 0,9   →  7 voix   ← le seuil seul ne suffit pas
  wespeaker voxceleb,      seuil 0,5   → 13 voix, parts 36/19/15/9/6/6 — étalé
  nemo titanet small,      seuil 0,5   → 19 voix, parts 49/24/11/4/3/2
  campplus zh_en advanced, seuil 0,5   → 13 voix, parts 55/32/3/2/2/2  ← concentré
  campplus zh_en advanced, seuil 0,8   →  4 voix, parts 58/36/3/2

Et sur un quart d'heure où les trois parlent vraiment (campplus, seuil 0,8) :
**43 % / 27 % / 26 %** — trois voix qui tiennent 96 % de la parole, contre
17 à 24 avec l'ancienne configuration. Le nombre de TOURS, lui, ne bouge pas
(124 dans les deux cas) : c'est bien l'étiquetage qui se recolle, pas le
découpage qui change.

Le modèle d'avant, `3dspeaker_..._sv_zh-cn_...`, est entraîné sur des voix
**chinoises** uniquement. Le nouveau (`..._sv_zh_en_..._advanced`) couvre le
chinois ET l'anglais, et sépare le français bien mieux — ce n'est pas une
opinion, ce sont les parts ci-dessus.

`--num-speakers` existe pour le jour où l'on connaît le compte (une réunion
sait qui elle a convié). Il reste à -1 par défaut : sur cette réunion, l'app
comptait DEUX participants désignés là où trois personnes parlaient, et imposer
un compte faux est pire que de le laisser deviner.

Ce fichier est du Python parce que sherpa-onnx n'a pas d'autre liaison : il vit
DANS le dépôt (donc dans l'image), tandis que le venv et les modèles viennent
d'un volume. C'est le seul Python de la chaîne, et il ne fait rien d'autre.

L'empreinte d'une voix est la MOYENNE normalisée des embeddings de ses tours de
parole les plus longs : un tour de deux secondes porte trop peu de signal pour
peser autant qu'un tour de trente.

── 2026-09-05 — CE SCRIPT NE VOIT PLUS JAMAIS UN FICHIER ENTIER (#1111) ──────

La diarisation de 1 h 36 a demandé 9,2 Go et le noyau l'a tuée (dmesg,
2026-09-03) : la matrice de distances du regroupement grandit avec le carré du
nombre de segments — 972 Mo à 5 min, 1,1 Go à 20 min, 9,2 Go à 96 min. Le
pipeline Ruby (`Transcription::Pipeline`) découpe donc le WAV en tranches sur
des silences et n'appelle ce script QUE sur une tranche à la fois ; les
étiquettes rendues ici sont donc LOCALES à la tranche, et c'est
`Transcription::Stitching` qui les recoud d'une tranche à l'autre par leurs
empreintes. Ce script reste un ouvrier mince : une tranche entre, des tours et
des empreintes sortent. La durée minimale d'un tour porteur d'empreinte est
passée par `--min-embedding-seconds` (réglage nommé côté Ruby,
`DIARIZATION_MIN_EMBEDDING_SECONDS`) plutôt que figée ici.
"""

import argparse
import json
import sys

import wave

import numpy as np
import sherpa_onnx

# Un tour plus court que ça ne nourrit pas l'empreinte (trop peu de signal),
# mais reste dans le transcript : on ne jette jamais de la parole. Défaut du
# drapeau `--min-embedding-seconds` ; la valeur effective vient du pipeline.
MIN_EMBEDDING_SECONDS = 1.5


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--wav", required=True)
    parser.add_argument("--segmentation", required=True)
    parser.add_argument("--embedding", required=True)
    parser.add_argument("--threads", type=int, default=3)
    parser.add_argument("--cluster-threshold", type=float, default=0.8)
    parser.add_argument("--num-speakers", type=int, default=-1)
    parser.add_argument("--min-embedding-seconds", type=float, default=MIN_EMBEDDING_SECONDS)
    args = parser.parse_args()

    # Lecture par `wave` (bibliothèque standard) plutôt que soundfile : l'entrée
    # est TOUJOURS un WAV PCM 16 bits mono 16 kHz — c'est notre propre étape
    # ffmpeg qui la produit, juste avant. soundfile exigerait la bibliothèque
    # système libsndfile sur la machine de prod pour lire un format qu'on
    # contrôle déjà de bout en bout ; une dépendance de moins à monter et à
    # maintenir. (C'est aussi ce que faisait le banc du spike.)
    with wave.open(args.wav) as f:
        sample_rate = f.getframerate()
        channels = f.getnchannels()
        raw = f.readframes(f.getnframes())
    samples = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    if channels > 1:
        samples = samples[::channels]

    config = sherpa_onnx.OfflineSpeakerDiarizationConfig(
        segmentation=sherpa_onnx.OfflineSpeakerSegmentationModelConfig(
            pyannote=sherpa_onnx.OfflineSpeakerSegmentationPyannoteModelConfig(
                model=args.segmentation
            ),
            num_threads=args.threads,
        ),
        embedding=sherpa_onnx.SpeakerEmbeddingExtractorConfig(
            model=args.embedding, num_threads=args.threads
        ),
        clustering=sherpa_onnx.FastClusteringConfig(
            num_clusters=args.num_speakers, threshold=args.cluster_threshold
        ),
    )
    diarization = sherpa_onnx.OfflineSpeakerDiarization(config)
    segments = diarization.process(samples).sort_by_start_time()

    extractor = sherpa_onnx.SpeakerEmbeddingExtractor(
        sherpa_onnx.SpeakerEmbeddingExtractorConfig(
            model=args.embedding, num_threads=args.threads
        )
    )

    turns = []
    par_locuteur: dict[str, list[tuple[float, np.ndarray]]] = {}
    for segment in segments:
        label = f"speaker_{segment.speaker}"
        turns.append({"start": segment.start, "end": segment.end, "speaker": label})
        duree = segment.end - segment.start
        if duree < args.min_embedding_seconds:
            continue
        debut = int(segment.start * sample_rate)
        fin = int(segment.end * sample_rate)
        stream = extractor.create_stream()
        stream.accept_waveform(sample_rate=sample_rate, waveform=samples[debut:fin])
        stream.input_finished()
        vecteur = np.asarray(extractor.compute(stream), dtype=np.float64)
        par_locuteur.setdefault(label, []).append((duree, vecteur))

    embeddings = {}
    for label, echantillons in par_locuteur.items():
        poids = np.array([d for d, _ in echantillons], dtype=np.float64)
        pile = np.vstack([v for _, v in echantillons])
        moyenne = np.average(pile, axis=0, weights=poids)
        norme = np.linalg.norm(moyenne)
        if norme > 0:
            moyenne = moyenne / norme
        embeddings[label] = [float(x) for x in moyenne]

    json.dump(
        {
            "duration": float(len(samples)) / sample_rate,
            "turns": turns,
            "embeddings": embeddings,
        },
        sys.stdout,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())

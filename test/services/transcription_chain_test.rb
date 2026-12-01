require "test_helper"
require "tmpdir"

# #1082 — « installée » ne veut pas dire « exécutable ».
#
# Le 2026-09-03, `/opt/transcription/bin/whisper-cli` existait, portait le bit
# `x`, et ne démarrait pas : `libwhisper.so.1` était introuvable. `File.executable?`
# répondait oui, la chaîne se déclarait disponible, et l'échec ressortait trois
# étapes plus loin sous un code qui accusait la reconnaissance de la parole.
#
# Ce banc gèle la règle qui empêche ce mensonge : **chaque exécutable est lancé**,
# et c'est son code de retour qui décide. Les faux binaires ci-dessous sont de
# vrais scripts shell — rien n'est doublé, c'est bien la détection qu'on mesure.
class TranscriptionChainTest < ActiveSupport::TestCase
  setup { Transcription::Chain.oublier! }
  teardown do
    %w[TRANSCRIPTION_ROOT FFMPEG_PATH TRANSCRIPTION_PROBE_TIMEOUT
       TRANSCRIPTION_RECHECK_SECONDS].each { |v| ENV.delete(v) }
    Transcription::Chain.oublier!
  end

  # ── Le défaut du 03/09, gelé ────────────────────────────────────────────────

  test "un binaire PRÉSENT et exécutable qui ne démarre pas compte comme manquant" do
    avec_chaine(whisper: SCRIPT_BIBLIOTHEQUE_ABSENTE) do
      manquants = Transcription::Chain.missing

      assert_not Transcription::Chain.available?,
        "un whisper-cli qui ne se charge pas ne rend pas la chaîne disponible"
      ligne = manquants.find { |m| m.include?("whisper-cli") }
      assert ligne, "whisper-cli doit être nommé parmi les manquants : #{manquants.inspect}"
      assert_includes ligne, "ne démarre pas"
      assert_includes ligne, "libwhisper.so.1",
        "la RAISON voyage jusqu'à error_detail, pas seulement le nom : #{ligne}"
    end
  end

  test "le message d'un binaire mort ne se confond pas avec celui d'un binaire absent" do
    mort = avec_chaine(whisper: SCRIPT_BIBLIOTHEQUE_ABSENTE) do
      Transcription::Chain.missing.find { |m| m.include?("whisper-cli") }
    end
    absent = avec_chaine(whisper: :aucun) do
      Transcription::Chain.missing.find { |m| m.include?("whisper-cli") }
    end

    assert_not_equal mort, absent
    assert_includes mort, "ne démarre pas"
    assert_not_includes absent, "ne démarre pas",
      "un élément réellement absent garde exactement le libellé d'avant #1082"
  end

  test "un élément absent garde le libellé « nom (chemin) », sans suffixe" do
    absent = avec_chaine(whisper: :aucun) do
      Transcription::Chain.missing.find { |m| m.include?("whisper-cli") }
    end
    assert_match(/\Awhisper-cli \(.*bin\/whisper-cli\)\z/, absent)
  end

  # ── Une chaîne saine reste saine ────────────────────────────────────────────

  test "des binaires qui démarrent rendent la chaîne disponible" do
    avec_chaine do
      assert_empty Transcription::Chain.missing
      assert Transcription::Chain.available?
    end
  end

  test "la sonde ne tourne qu'une fois, pas une fois par appel" do
    avec_chaine do |racine|
      compteur = File.join(racine, "appels")
      3.times { Transcription::Chain.missing }

      assert_equal 1, File.read(compteur).lines.size,
        "une vérification ne doit pas coûter une réunion : un lancement, pas trois"
    end
  end

  test "changer les chemins périme le mémo — sinon un worker mentirait après un remontage" do
    avec_chaine { assert Transcription::Chain.available? }
    avec_chaine(whisper: SCRIPT_BIBLIOTHEQUE_ABSENTE) do
      assert_not Transcription::Chain.available?,
        "la racine a changé : le mémo doit être re-sondé"
    end
  end

  test "une chaîne EN PANNE se re-sonde après le délai, une chaîne saine non" do
    ENV["TRANSCRIPTION_RECHECK_SECONDS"] = "0"
    avec_chaine(whisper: SCRIPT_BIBLIOTHEQUE_ABSENTE) do |racine|
      2.times { Transcription::Chain.missing }
      assert_operator File.read(File.join(racine, "appels")).lines.size, :>=, 2,
        "réparer le montage doit suffire — sans redémarrer le conteneur"
    end
  end

  # ── Un binaire qui pend ne bloque pas la queue ──────────────────────────────

  test "un binaire qui ne rend jamais la main est coupé par le délai, et compté manquant" do
    ENV["TRANSCRIPTION_PROBE_TIMEOUT"] = "1"
    debut = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ligne = avec_chaine(whisper: SCRIPT_QUI_PEND) do
      Transcription::Chain.missing.find { |m| m.include?("whisper-cli") }
    end
    ecoule = Process.clock_gettime(Process::CLOCK_MONOTONIC) - debut

    assert ligne, "un binaire qui pend est manquant, pas disponible"
    assert_includes ligne, "n'a pas répondu"
    assert_operator ecoule, :<, 20,
      "la queue transcription est à concurrence 1 : une sonde qui pend l'arrête entièrement"
  end

  # ── Les réglages de la diarisation, gelés ───────────────────────────────────
  #
  # Michael, 2026-09-04 : « 63 voix ont été détectées alors que nous étions 3 ».
  # Deux défauts se cumulaient — un encodeur entraîné sur des voix chinoises
  # uniquement, et le seuil de regroupement par défaut de sherpa-onnx repris tel
  # quel. Les mesures qui ont tranché sont en tête de `script/transcription/diarize.py`.
  #
  # Ces trois tests ne prouvent pas que la diarisation est bonne — ça, seule
  # une vraie réunion le dit. Ils empêchent que les valeurs mesurées repartent
  # en silence, ce qui est exactement ce qui s'est passé : le spike avait figé
  # 0,5 et eres2net sur un extrait court à deux voix, et personne n'y est revenu.

  test "l'encodeur de voix est celui qui sépare le français, pas celui du spike" do
    assert_includes Transcription::Chain.embedding_model, "campplus_sv_zh_en"
    assert_not_includes Transcription::Chain.embedding_model, "eres2net",
      "eres2net est entraîné sur des voix chinoises : 17 voix là où il en fallait 3"
  end

  test "le seuil de regroupement vaut 0,8, et se règle sans redéployer" do
    assert_equal "0.8", Transcription::Chain.cluster_threshold
    ENV["DIARIZATION_CLUSTER_THRESHOLD"] = "0.9"
    assert_equal "0.9", Transcription::Chain.cluster_threshold
  ensure
    ENV.delete("DIARIZATION_CLUSTER_THRESHOLD")
  end

  test "le nombre de voix reste DEVINÉ par défaut" do
    # Sur la réunion qui a ouvert le sujet, l'app comptait DEUX participants
    # désignés là où trois personnes parlaient : imposer un compte faux est pire
    # que de laisser deviner. La porte existe, elle n'est pas franchie d'office.
    assert_equal "-1", Transcription::Chain.num_speakers
    ENV["DIARIZATION_NUM_SPEAKERS"] = "3"
    assert_equal "3", Transcription::Chain.num_speakers
  ensure
    ENV.delete("DIARIZATION_NUM_SPEAKERS")
  end

  # ── Le rapport de diagnostic ────────────────────────────────────────────────

  test "le rapport nomme les sept éléments, avec présent / démarre / la raison" do
    avec_chaine(whisper: SCRIPT_BIBLIOTHEQUE_ABSENTE) do
      rapport = Transcription::Chain.report
      assert_equal 7, rapport.size
      assert_equal %i[ffmpeg whisper_cli whisper_model python segmentation_model
                      embedding_model diarize_script], rapport.map { |e| e[:cle] }

      whisper = rapport.find { |e| e[:cle] == :whisper_cli }
      assert whisper[:present], "il EST là — c'est tout le sujet"
      assert_not whisper[:demarre]
      assert_includes whisper[:message], "libwhisper.so.1"
    end
  end

  test "le diagnostic se lit sans base ni SSH" do
    texte = avec_chaine(whisper: SCRIPT_BIBLIOTHEQUE_ABSENTE) { Transcription::Chain.diagnostic }

    assert_includes texte, "NE DÉMARRE PAS"
    assert_includes texte, "libwhisper.so.1"
    assert_includes texte, "modèle whisper"
  end

  # ── #1111 — les sept réglages du découpage par tranches ─────────────────────
  # Chacun est NOMMÉ, dérivé d'une mesure citée dans `Chain`, et surchargeable
  # par variable d'environnement sans redéployer : un réglage figé en dur serait
  # exactement ce que l'issue refuse.
  REGLAGES_TRANCHES = {
    slice_seconds: [ "DIARIZATION_SLICE_SECONDS", 900.0, "600" ],
    slice_window_seconds: [ "DIARIZATION_SLICE_WINDOW_SECONDS", 60.0, "30" ],
    silence_seconds: [ "DIARIZATION_SILENCE_SECONDS", 0.5, "0.8" ],
    silence_noise_db: [ "DIARIZATION_SILENCE_NOISE_DB", -30.0, "-35" ],
    stitch_threshold: [ "DIARIZATION_STITCH_THRESHOLD", 0.55, "0.7" ],
    negligible_share: [ "DIARIZATION_NEGLIGIBLE_SHARE", 0.01, "0.02" ],
    min_embedding_seconds: [ "DIARIZATION_MIN_EMBEDDING_SECONDS", 1.5, "2" ]
  }.freeze

  test "les réglages du découpage ont les valeurs mesurées, et chacun se surcharge par l'environnement" do
    REGLAGES_TRANCHES.each do |methode, (variable, defaut, surcharge)|
      ENV.delete(variable)
      assert_equal defaut, Transcription::Chain.public_send(methode), "#{methode} : valeur mesurée"
      ENV[variable] = surcharge
      assert_equal surcharge.to_f, Transcription::Chain.public_send(methode), "#{methode} : surcharge par #{variable}"
    ensure
      ENV.delete(variable)
    end
  end

  test "la fenêtre de coupe est plus courte que la tranche, et la durée d'empreinte est passée au script" do
    assert_operator Transcription::Chain.slice_window_seconds, :<, Transcription::Chain.slice_seconds / 2
    assert_includes File.read(Transcription::Chain.diarize_script), "--min-embedding-seconds"
  end

  private

  SCRIPT_SAIN = "#!/bin/sh\nexit 0\n".freeze
  SCRIPT_BIBLIOTHEQUE_ABSENTE = <<~SH.freeze
    #!/bin/sh
    echo "$0: error while loading shared libraries: libwhisper.so.1: cannot open shared object file: No such file or directory" >&2
    exit 127
  SH
  SCRIPT_QUI_PEND = "#!/bin/sh\nsleep 60\n".freeze

  # Une chaîne complète dans un tmpdir : de VRAIS fichiers aux vrais chemins,
  # et c'est la vraie détection qui les trouve. `whisper:` remplace le seul
  # whisper-cli — par un autre script, ou par `:aucun` pour ne pas le poser.
  # Chaque lancement de whisper-cli laisse une ligne dans `appels`, ce qui rend
  # le nombre de sondes MESURABLE plutôt que supposé.
  def avec_chaine(whisper: SCRIPT_SAIN)
    Dir.mktmpdir("chaine") do |racine|
      FileUtils.mkdir_p(File.join(racine, "bin"))
      FileUtils.mkdir_p(File.join(racine, "venv/bin"))
      FileUtils.mkdir_p(File.join(racine, "models/sherpa-onnx-pyannote-segmentation-3-0"))

      poser(File.join(racine, "venv/bin/python"), SCRIPT_SAIN)
      poser(File.join(racine, "bin/ffmpeg"), SCRIPT_SAIN)
      unless whisper == :aucun
        journal = File.join(racine, "appels")
        poser(File.join(racine, "bin/whisper-cli"),
              whisper.sub("#!/bin/sh\n", "#!/bin/sh\necho lance >> #{journal}\n"))
      end
      [ "models/ggml-large-v3-turbo-q5_0.bin",
        "models/sherpa-onnx-pyannote-segmentation-3-0/model.onnx",
        "models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx" ].each do |relatif|
        File.write(File.join(racine, relatif), "")
      end

      ENV["TRANSCRIPTION_ROOT"] = racine
      ENV["FFMPEG_PATH"] = File.join(racine, "bin/ffmpeg")
      yield racine
    ensure
      ENV.delete("TRANSCRIPTION_ROOT")
      ENV.delete("FFMPEG_PATH")
      Transcription::Chain.oublier!
    end
  end

  def poser(chemin, contenu)
    File.write(chemin, contenu)
    File.chmod(0o755, chemin)
  end
end

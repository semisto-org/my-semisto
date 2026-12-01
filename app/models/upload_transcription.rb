# Docs & Files (ISC-1293→1304, #1259) — TRANSCRIRE UN FICHIER AUDIO DÉPOSÉ.
#
# Un mémo vocal, une interview, une conférence enregistrée hors agenda : le
# fichier arrive dans le coffre d'un projet et il n'y avait aucun moyen de le
# transcrire, alors que le pipeline serveur tournait déjà pour les réunions.
#
# ── D3 — UN SEUL PIPELINE, UNE SEULE SERRURE ────────────────────────────────
# Rien n'est réécrit : `Transcription::Pipeline` reçoit CET objet comme il
# reçoit un `MeetingTranscript`, parce que les deux incluent `Transcribable`. Le
# job frère (`UploadTranscriptionJob`) porte la MÊME clé de concurrence que
# `TranscriptionJob` — les fichiers et les réunions font la queue derrière la
# même serrure, à une transcription à la fois pour toute l'app.
#
# ── D4 — RETRANSCRIRE N'ÉCRASE JAMAIS ───────────────────────────────────────
# Un fichier peut porter PLUSIEURS transcriptions (pas d'index unique sur
# `upload_id`) : chaque passe produit son propre Document, et le fichier les
# liste, la plus récente en tête. Ce qui est interdit, c'est le DOUBLE ENFILAGE
# — deux transcriptions en vol pour le même fichier : `lancer!` le refuse
# nommément (`Processing`), au MODÈLE, donc aussi pour l'API et la console.
#
# ── D2 — L'AUTEUR DU DOCUMENT EST CELUI QUI A CLIQUÉ ────────────────────────
# Pas Nova : aucun modèle de langage n'écrit ici, c'est une transcription brute.
# Le document est un recordable ORDINAIRE, composé dans le même bucket et sous
# le même parent que le fichier — il hérite donc de la spine (commentaires,
# abonnements, corbeille, journal, recherche, API) sans une ligne de code
# dédiée.
class UploadTranscription < ApplicationRecord
  # ISC-1072 (#1170) — la garde d'écriture vit au MODÈLE : un lecteur non membre
  # du projet se voit refuser ici, pas seulement à l'écran.
  include ProjectWriteGuarded
  # Le contrat que `Transcription::Pipeline` appelle, partagé mot pour mot avec
  # les réunions.
  include Transcribable

  # Le refus NOMMÉ du double enfilage — l'API le traduit en 409, l'écran en une
  # phrase. Jamais un fourre-tout, jamais un second job.
  class Processing < StandardError; end
  # Le fichier n'est ni audio ni vidéo : il n'y a rien à transcrire. 422.
  class NotTranscribable < StandardError; end

  # Ce que le pipeline sait lire, et ce que l'action propose. Un PRÉFIXE de type
  # MIME plutôt qu'une liste d'extensions : ffmpeg avale tout ce qui porte une
  # piste sonore, et énumérer les conteneurs serait se condamner à oublier le
  # prochain.
  #
  # La question se pose sur le type EN BASE, et il faut savoir d'où il vient :
  # ActiveStorage ré-identifie chaque blob au dépôt (`identify: true` par
  # défaut), si bien que ce n'est ni l'extension ni le type déclaré par le
  # navigateur qui décident, mais l'arbitrage de Marcel entre les trois.
  # Mesuré : un `.webm` déposé par le navigateur ressort `video/webm`, un
  # `.m4a` `audio/mp4` — les deux passent. Un fichier dont l'extension MENT
  # (contenu vidéo sous un nom `.m4a`) ressort `application/x-matroska` et ne
  # se verra pas proposer l'action : c'est un cas de nom faux, et le repli
  # honnête est de ne rien promettre plutôt que de deviner.
  MEDIA_PREFIXES = %w[audio/ video/].freeze

  belongs_to :upload
  belongs_to :created_by, class_name: "User"
  # Le Document produit. Nul tant que le pipeline n'a pas fini ; `optional`
  # aussi après coup, parce qu'un document jeté à la corbeille puis supprimé ne
  # doit pas emporter la trace de ce qui l'a produit.
  belongs_to :document, optional: true

  scope :recentes, -> { order(created_at: :desc, id: :desc) }

  after_commit :diffuser

  def self.failure_i18n_scope = "upload_transcription.echec"

  # Le fichier lui-même, sous le nom que le pipeline attend. C'est tout ce qu'il
  # faut pour que `Transcription::Pipeline` marche ici sans modification :
  # `attached?`, `filename`, `download`.
  def audio = upload.file

  # ── Le lancement (ISC-1294/1295) ───────────────────────────────────────────
  #
  # UN SEUL point d'entrée pour l'écran, l'API et la console. Les deux refus
  # sont posés ICI, au modèle : un type de fichier qui n'a pas de son, et une
  # transcription déjà en vol. C'est ce qui rend « pas de double enfilage » vrai
  # pour une requête forgée comme pour un double clic.
  def self.lancer!(upload:, by:)
    raise NotTranscribable unless upload.transcribable_media?
    raise Processing if en_vol_pour(upload).exists?

    create!(upload: upload, created_by: by)
  end

  def self.en_vol_pour(upload) = where(upload: upload, status: %w[pending processing])

  # Relancer après un échec — ou le jour où la chaîne serveur arrive enfin. Le
  # `work` n'est PAS remis à zéro : le pipeline reprend à la première tranche
  # manquante (ISC-1029), et cinq heures déjà transcrites ne se rejouent pas.
  def relancer!
    raise Processing if busy?

    update!(status: "pending", error_code: nil, error_detail: nil)
    self
  end

  # ── L'arrivée (ISC-1296/1297) ──────────────────────────────────────────────

  def mark_ready!(lines:, embeddings: {}, duration_seconds: nil, processing_seconds: nil)
    update!(status: "ready", lines: lines, error_code: nil, error_detail: nil,
            duration_seconds: duration_seconds || self.duration_seconds,
            processing_seconds: processing_seconds)
    # La garde anti-doublon lit `saved_change_to_status?`, qui ne parle que de
    # la DERNIÈRE sauvegarde — et `creer_le_document!` ré-enregistre cet objet
    # pour y poser `document_id`. Sans ce relevé pris AVANT, la seule
    # notification qui compte se faisait avaler : mesuré, la ligne « prête » ne
    # partait pas.
    changement = saved_change_to_status?
    # Le document AVANT la notification, jamais après : la ligne « prête » est un
    # lien vers lui, et elle n'aurait rien à pointer.
    creer_le_document!
    notifier_la_fin!(kind_de_notification("ready"), changement: changement)
  end

  # Les VOIX, numérotées dans leur ordre d'apparition. La diarisation rend des
  # étiquettes opaques (`SPEAKER_00`) ; ce qu'on montre, c'est « Voix 1 ».
  def voix_ordonnees = lines.filter_map { |ligne| ligne["speaker"].presence }.uniq

  # D1 — les tours de parole ne sont préfixés QUE s'il y a plus d'une voix. Une
  # seule voix (le cas d'un mémo vocal), c'est du texte suivi : « Voix 1 : » sur
  # chaque paragraphe serait du bruit sur toute la page.
  def plusieurs_voix? = voix_ordonnees.size > 1

  # Le titre du document produit. Dérivé du titre du fichier, pas du nom du
  # blob : c'est le titre que la personne a pu corriger (#816).
  def titre_du_document
    I18n.t("upload_transcription.document_titre", titre: upload.title.to_s.presence || upload.file.filename.to_s)
  end

  # ── Le corps du document (ISC-1296) ────────────────────────────────────────
  #
  # Du HTML pour ActionText, composé ici plutôt que dans une vue : il est écrit
  # par un JOB, hors requête, et une vue rendue hors requête est exactement ce
  # qui a fait naître la règle « `_stream` est user-agnostique ». Tout ce qui
  # vient du fichier est échappé — un nom de fichier est une donnée.
  def corps_du_document
    entete = I18n.t("upload_transcription.document_entete", lien: lien_vers_le_fichier)
    ([ "<p>#{entete}</p>" ] + paragraphes).join("\n")
  end

  private

  def lien_vers_le_fichier
    chemin = Rails.application.routes.url_helpers.upload_path(upload.recording)
    nom = ERB::Util.html_escape(upload.title.to_s.presence || upload.file.filename.to_s)
    %(<a href="#{ERB::Util.html_escape(chemin)}">#{nom}</a>)
  end

  # Un paragraphe par tour de parole. Les répliques successives d'une même voix
  # ne sont pas recollées : le pipeline les a déjà fusionnées par tour (`Merge`),
  # et une seconde fusion ici inventerait des découpes.
  def paragraphes
    numeros = voix_ordonnees.each_with_index.to_h { |etiquette, rang| [ etiquette, rang + 1 ] }
    prefixer = plusieurs_voix?

    lines.filter_map do |ligne|
      texte = ligne["text"].to_s.strip
      next if texte.blank?

      corps = ERB::Util.html_escape(texte)
      if prefixer
        voix = I18n.t("upload_transcription.voix", numero: numeros[ligne["speaker"]] || 1)
        corps = "<strong>#{ERB::Util.html_escape(voix)}</strong> #{corps}"
      end
      "<p>#{corps}</p>"
    end
  end

  # Le Document, composé comme n'importe quel document du coffre : même bucket,
  # MÊME PARENT que le fichier (son dossier, ou la racine du coffre s'il y est).
  # `Recording.compose!` est la seule porte — c'est elle qui donne au document
  # toute la spine, sans qu'une ligne soit écrite pour ça ici.
  def creer_le_document!
    recording_du_fichier = upload.recording or return

    recording = Recording.compose!(
      bucket: recording_du_fichier.bucket, creator: created_by,
      parent: recording_du_fichier.parent, recordable: Document.new,
      title: titre_du_document
    )
    recording.recordable.update!(body: corps_du_document)
    recording.subscribe!(created_by)
    recording.record_event!(actor: created_by, action: "created")
    update!(document: recording.recordable)
  end

  # ── #1112 (ISC-1031), même mécanique que les réunions ──────────────────────
  #
  # UN destinataire : celui qui a cliqué. AUCUN acteur : le serveur a fini de
  # calculer, ce n'est l'acte de personne, et coller l'avatar du déposant sur la
  # ligne lui ferait croire qu'il s'est écrit à lui-même.
  #
  # La ligne « prête » est accrochée au recording du DOCUMENT — c'est là que
  # mène le clic, et c'est ce que l'issue demande. Les deux autres restent sur
  # le recording du FICHIER : c'est là qu'on relance.
  def kind_de_notification(issue) = "upload_transcript_#{issue}"

  def notifier_la_fin!(kind, changement: saved_change_to_status?)
    return unless changement

    rec = (document&.recording if ready?) || upload.recording
    return if rec.nil?

    rec.notify!(kind: kind, actor: nil, recipients: [ created_by ])
  end

  # Live (record-level, user-agnostique) : la pastille d'état et le lien vers le
  # document se rejouent chez TOUS les lecteurs de la page du fichier. Le HTML
  # est rendu hors requête — donc que des liens GET, jamais un formulaire (son
  # jeton CSRF serait faux). Les affordances qui écrivent vivent dans une frame
  # chargée par utilisateur.
  def diffuser
    self.class.diffuser(upload)
  end

  def self.diffuser(upload)
    Turbo::StreamsChannel.broadcast_update_to(
      [ upload, :transcription ],
      target: ActionView::RecordIdentifier.dom_id(upload, :upload_transcription_stream),
      partial: "uploads/transcripts/stream",
      locals: { upload: upload }
    )
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = upload.recording&.bucket
end

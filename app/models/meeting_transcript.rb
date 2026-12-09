# T7 Réunions (ISC-816/824/825, #997) — LE TRANSCRIPT d'une réunion. Un par
# événement, annexe hors-spine comme l'ODJ, les notes et les actions : ce qui
# mérite la spine, c'est le COMPTE RENDU (`minutes`), que Nova écrira en T8 à
# partir d'ici.
#
# ── Les deux portes (D8) ─────────────────────────────────────────────────────
# `deposer_audio!` — quiconque a accès dépose l'enregistrement ; le job serveur
# convertit, transcrit, diarise, fusionne. `deposer_json!` — quiconque a accès
# dépose un transcript DÉJÀ fait, au format plat `[{speaker, text}]` (celui que
# MacWhisper exporte, vérifié sur un vrai export). Le second chemin ne dépend
# de RIEN : il marche identiquement quand la chaîne serveur est absente de la
# machine, et c'est exactement ce que D8 exige.
#
# ── L'état, rendu tel quel ───────────────────────────────────────────────────
# pending → processing → ready|failed, plus `unavailable` quand la chaîne n'est
# pas installée. Aucun état n'est deviné : le job les pose, la pastille les lit,
# et la diffusion Turbo les propage en direct chez tous les lecteurs de la page.
class MeetingTranscript < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded
  # #1259 — LE CONTRAT DU PIPELINE, extrait sans changer une virgule de ce qui
  # se passe ici : états, plan de coupe, tranches acquises, horloge et plafond
  # de traitement, `mark_failed!` / `mark_unavailable!`, `failure_key`. La
  # transcription d'un fichier de Docs & Files (`UploadTranscription`) l'inclut
  # à son tour — un seul pipeline, une seule serrure, un seul contrat.
  include Transcribable

  # Les refus NOMMÉS — l'API les traduit (409/422), l'écran aussi ; jamais un
  # fourre-tout `invalid`.
  class InvalidPayload < StandardError; end
  class Processing < StandardError; end
  # Parité interface ↔ API — relancer une transcription sans enregistrement à
  # retranscrire n'a pas de sens (transcript déposé en JSON, D8).
  class NoAudio < StandardError; end

  SOURCES = %w[server uploaded].freeze
  # Ce qu'on garde d'une réplique pour la vignette d'une voix — la pastille de
  # la page de réunion et l'API (« …je propose qu'on commence par la planche
  # nord… »). L'ÉCRAN d'attribution, lui, ne tronque plus rien (ISC-1016).
  EXCERPT_LENGTH = 90
  # #1109 (ISC-1016) — combien de répliques on montre par voix sur l'écran
  # d'attribution. Cinq, parce qu'une seule ne suffit jamais : la première
  # réplique d'une voix est une salutation ou un réglage de micro, et rien là
  # dedans ne désigne quelqu'un.
  EXCERPTS_PER_VOICE = 5
  # Le garde-fou du transcript mis à plat (`to_text`). Une réunion ordinaire
  # passe très en dessous — les 854 répliques de la première vraie réunion
  # transcrite pèsent quelques dizaines de milliers de caractères ; le seuil ne
  # se déclenche que pour une journée entière enregistrée d'un bout à l'autre.
  MAX_TEXT_LENGTH = 200_000
  # On coupe AU MILIEU, jamais à la fin : le début d'une réunion porte le
  # déroulé, la fin porte les décisions et les engagements — c'est exactement ce
  # qu'un compte rendu doit restituer, et une troncature par la queue le
  # jetterait. Le marqueur est écrit en clair dans le texte pour que Nova sache
  # qu'il lui manque un morceau plutôt que de croire la réunion finie là.
  TRUNCATION_MARKER = "[…] transcription tronquée au milieu […]".freeze

  # Le plafond d'un travail « en cours » (#1092), l'horloge qui le mesure et les
  # codes d'échec vivent désormais dans `Transcribable` — à l'identique, mêmes
  # constantes, mêmes valeurs : `MeetingTranscript::PROCESSING_FACTOR` et
  # `MeetingTranscript::FAILURE_CODES` continuent de répondre.

  belongs_to :schedule_entry
  belongs_to :created_by, class_name: "User"
  has_many :speakers, -> { order(:position, :id) }, class_name: "MeetingTranscriptSpeaker",
           dependent: :destroy, inverse_of: :meeting_transcript

  # L'enregistrement lui-même. Pas de validation de type ici : le pipeline
  # accepte tout ce que ffmpeg sait lire, et refuser à la porte ce que la chaîne
  # aurait digéré serait un faux zèle. Un format illisible ressort en `failed`
  # avec son code, ce qui est plus honnête qu'un refus au dépôt.
  has_one_attached :audio

  validates :source, inclusion: { in: SOURCES }

  after_commit :diffuser

  # L'état, les prédicats et `busy?` viennent de `Transcribable`.
  def from_server? = source == "server"

  # #1259 — la famille de phrases qui traduit un code d'échec. Celle des
  # réunions nomme la porte D8 (« dépose un transcript déjà fait ») : elle ne
  # peut pas être partagée avec un fichier audio, qui n'a pas cette porte.
  def self.failure_i18n_scope = "meeting_transcript.echec"

  # ── Les deux dépôts ────────────────────────────────────────────────────────

  # Le dépôt d'AUDIO (ISC-816) : la fiche naît en `pending`, le job prend la
  # suite. Remplacer un audio est permis (on s'est trompé de fichier) tant que
  # le pipeline n'a pas la main.
  def self.deposer_audio!(entry:, by:, fichier:)
    # ISC-1260 (#1255) — un transcript n'a de sens que sur une RÉUNION. La règle
    # est levée par l'événement, jamais recopiée ici.
    entry.ensure_meeting!
    transcript = pour(entry) || new(schedule_entry: entry, created_by: by)
    raise Processing if transcript.persisted? && transcript.busy?

    # Un NOUVEL audio remet le travail par tranches à zéro (#1111) : le plan
    # de coupe et les tranches acquises appartenaient à l'ancien fichier.
    transcript.assign_attributes(status: "pending", source: "server", lines: [], work: {},
                                 error_code: nil, error_detail: nil, processing_seconds: nil,
                                 duration_seconds: nil, processing_started_at: nil)
    transcript.save!
    transcript.speakers.destroy_all
    transcript.audio.attach(fichier)
    transcript
  end

  # Le dépôt d'un transcript DÉJÀ fait (D8). Le format qui fait foi est la liste
  # plate `[{"speaker": "...", "text": "..."}]` ; on accepte aussi qu'elle soit
  # enveloppée dans un objet (`lines`, `segments`, `transcript`), parce que les
  # exports en font parfois autant et qu'un déballage n'est pas une tolérance
  # coupable. Tout le reste est refusé, nommément.
  def self.deposer_json!(entry:, by:, contenu:)
    entry.ensure_meeting! # ISC-1260 (#1255)
    lignes = parse(contenu)
    transcript = pour(entry) || new(schedule_entry: entry, created_by: by)
    raise Processing if transcript.persisted? && transcript.busy?

    transcript.assign_attributes(status: "ready", source: "uploaded", lines: lignes,
                                 error_code: nil, error_detail: nil, processing_seconds: nil)
    transcript.save!
    transcript.rebuild_speakers!
    transcript
  end

  def self.pour(entry) = find_by(schedule_entry_id: entry.id)

  # Lit une charge utile — chaîne JSON, fichier téléversé, tableau déjà décodé —
  # et rend des lignes propres. Refus NOMMÉ dès que la forme n'y est pas : le
  # silence sur un JSON mal formé produirait un transcript vide sans que
  # personne comprenne pourquoi.
  def self.parse(contenu)
    brut = contenu.respond_to?(:read) ? contenu.read : contenu
    donnees = brut.is_a?(String) ? JSON.parse(brut) : brut
    donnees = %w[lines segments transcript].filter_map { |k| donnees[k] }.first if donnees.is_a?(Hash)
    raise InvalidPayload unless donnees.is_a?(Array)

    lignes = donnees.filter_map { |ligne| ligne_propre(ligne) }
    raise InvalidPayload if lignes.empty?

    lignes
  rescue JSON::ParserError
    raise InvalidPayload
  end

  def self.ligne_propre(ligne)
    return nil unless ligne.is_a?(Hash)

    ligne = ligne.with_indifferent_access
    texte = ligne[:text].to_s.strip
    locuteur = ligne[:speaker].to_s.strip
    return nil if texte.blank? || locuteur.blank?

    { "speaker" => locuteur, "text" => texte }.tap do |propre|
      propre["start"] = ligne[:start].to_f if ligne[:start].present?
      propre["end"] = ligne[:end].to_f if ligne[:end].present?
    end
  end
  private_class_method :ligne_propre

  # ── Les voix ───────────────────────────────────────────────────────────────

  # (Re)compose la liste des voix d'après les lignes : une par étiquette
  # distincte, dans l'ordre d'apparition, avec la première réplique parlante en
  # vignette. Les ATTRIBUTIONS déjà faites survivent (on ne réattribue pas ce
  # qu'un humain a déjà tranché), les empreintes aussi.
  def rebuild_speakers!(embeddings: {})
    etiquettes = lines.map { |l| l["speaker"] }.uniq
    existantes = speakers.index_by(&:label)

    etiquettes.each_with_index do |etiquette, index|
      voix = existantes[etiquette] || speakers.build(label: etiquette)
      voix.position = index
      voix.excerpt = extrait_pour(etiquette)
      voix.embedding = embeddings[etiquette] if embeddings[etiquette].present?
      voix.save!
    end
    speakers.where.not(label: etiquettes).destroy_all
    speakers.reset
  end

  # Nombre de voix attribuées / total — la pastille « Voix attribuées · 6/6 ».
  def voices_total = speakers.size
  # #1110 (ISC-1022) — « attribuée » ne veut pas dire « attribuée à un compte » :
  # une voix posée sur un contact est attribuée comme les autres. Le compteur
  # passe donc par `attributed?`, qui tranche une fois pour toutes.
  def voices_attributed = speakers.count(&:attributed?)
  def voices_complete? = voices_total.positive? && voices_attributed == voices_total

  # Les CANDIDATS à l'attribution (#1110, ISC-1020) — L'UNION, jamais un filtre.
  #
  # Le cas Eric, mesuré en production le 2026-09-04 (ScheduleEntry 2180) : deux
  # invités, UN seul présent réel, et un sélecteur qui ne proposait qu'un nom.
  # La règle d'avant repliait sur les invités seulement quand PERSONNE n'était
  # coché — elle protégeait du zéro, pas du un. Or « présent réel » est un
  # battement de navigateur (`touch_presence!`) : une réunion autour d'une table
  # avec un seul portable ouvert produit un seul présent, et les autres
  # disparaissaient de la liste alors qu'ils étaient dans la pièce.
  #
  # Donc : présents réels ∪ participants invités ∪ organisateurs. Trois sources,
  # parce que chacune rate les deux autres — un organisateur qui n'a pas été
  # invité comme participant parle quand même, et #746 a délibérément séparé les
  # deux listes. La présence ne RETIRE plus personne ; elle continue de dire
  # quelque chose (`attended_candidate_ids`), et l'écran s'en sert pour ranger
  # les plus probables en tête.
  #
  # La porte reste `designatable_ids` (#876), celle de l'ODJ et du relevé
  # d'actions : humains du hub qui PORTE l'événement, jamais Nova, jamais
  # quelqu'un d'un autre hub — l'isolation ne se délègue pas à la liste que
  # l'écran a bien voulu proposer.
  def candidates
    User.where(id: schedule_entry.designatable_ids(candidate_user_ids)).par_nom
  end

  # Ceux que la présence a vraiment vus — l'écran les distingue (ce sont les plus
  # probables, et l'information a de la valeur), il ne les isole plus.
  def attended_candidate_ids
    schedule_entry.meeting_presences.attended.pluck(:user_id)
  end

  # Le cas Coralie (#1110, ISC-1021) — les PERSONNES SANS COMPTE proposables.
  #
  # Pas « tous les contacts du hub » : le CRM de Semisto compte les participants
  # de toutes les formations, et cinq voix × mille contacts feraient une page de
  # plusieurs centaines de kilo-octets pour proposer neuf cent quatre-vingt-dix
  # noms qui n'ont jamais mis les pieds en réunion. La règle, nommée : les
  # contacts du hub QUI ONT DÉJÀ reçu une voix — c'est-à-dire exactement ce que
  # l'issue demande, « Coralie reste identifiable d'une réunion à l'autre ».
  # N'importe quel autre contact se rejoint en tapant son nom (ISC-1023), qui
  # RETROUVE l'existant avant d'en créer un.
  def contact_candidates
    return Contact.none if hub.nil?

    hub.contacts.people
       .where(id: MeetingTranscriptSpeaker.where.not(contact_id: nil).select(:contact_id))
       .order(:first_name, :last_name, :organisation_name)
  end

  def hub = schedule_entry.recording&.bucket&.hub

  # #1109 (ISC-1016) — LES RÉPLIQUES QU'ON MONTRE POUR RECONNAÎTRE UNE VOIX.
  #
  # La règle, et c'est elle que le test gèle : on découpe les répliques de la
  # voix en `limite` TRANCHES ÉGALES de sa participation, et on garde de chaque
  # tranche LA PLUS LONGUE. Deux propriétés, chacune payée par une moitié de la
  # règle :
  #   • réparties — « les cinq premières » ne montrerait que les salutations
  #     d'ouverture, qui sont exactement le défaut que Michael signale ;
  #   • parlantes — « trois mots » n'identifie personne, et la plus longue d'une
  #     tranche est celle où quelqu'un dit quelque chose de soi.
  #
  # Ni troncature ni mise en forme : la vue affiche la phrase ENTIÈRE. Chaque
  # extrait porte son rang dans le transcript (pour se repérer) et ses bornes
  # temporelles quand la ligne en a (pour l'écoute, ISC-1017).
  def extraits_pour(etiquette, limite: EXCERPTS_PER_VOICE)
    repliques = lines.each_with_index.filter_map do |ligne, rang|
      ligne.merge("rang" => rang) if ligne["speaker"] == etiquette
    end
    return [] if repliques.empty?

    tranches = [ limite, repliques.size ].min
    bornes = (0..tranches).map { |k| (k * repliques.size / tranches.to_f).round }
    (0...tranches).filter_map do |k|
      groupe = repliques[bornes[k]...bornes[k + 1]]
      groupe.presence&.max_by { |ligne| ligne["text"].to_s.length }
    end
  end

  # Le transcript LU : chaque ligne avec le nom de la personne quand la voix est
  # attribuée, l'étiquette brute sinon. C'est ce que rend la modale transcript
  # (ISC-824) et ce que sert l'API.
  def resolved_lines
    noms = speakers.index_by(&:label)
    lines.map do |ligne|
      voix = noms[ligne["speaker"]]
      ligne.merge("speaker_name" => voix&.display_name || ligne["speaker"],
                  "speaker_id" => voix&.id, "user_id" => voix&.user_id,
                  "contact_id" => voix&.contact_id)
    end
  end

  # Le transcript MIS À PLAT, une réplique par ligne au format « Nom : texte ».
  # C'est la forme que lit Nova quand elle rédige le compte rendu (T8) : la même
  # résolution des voix que la modale, sans le HTML ni les horodatages, qui ne
  # lui apprendraient rien et coûteraient des tokens à chaque ligne.
  #
  # Rendu PUR : ni garde d'état ni `presence`. Savoir qu'un transcript `pending`
  # n'a rien à donner est une décision sur l'ÉTAT, elle vit chez l'appelant
  # nommé (`ScheduleEntry#transcript_text`) plutôt que dupliquée ici.
  def to_text
    tronquer_au_milieu(resolved_lines.map { |l| "#{l['speaker_name']} : #{l['text']}" }.join("\n"))
  end

  # ── Le travail par tranches (#1111, ISC-1025/1029/1030) ────────────────────
  # `work` : { "plan" => [{ "index", "start", "end" }, …],
  #            "slices" => { "0" => { "segments", "turns", "embeddings", "seconds" }, … } }
  # Le plan de coupe est calculé une fois par audio ; chaque tranche terminée
  # y est écrite avec ce que whisper et la diarisation ont rendu (temps
  # absolus). C'est l'ACQUIS d'une transcription : un job relancé après un
  # redéploiement reprend à la première tranche manquante, et l'écran lit
  # « tranche 4 sur 22 » à chaque écriture, par la diffusion habituelle.
  # `start_processing!` et la relance ne touchent PAS à `work` ; seul un nouvel
  # audio le remet à zéro (`deposer_audio!`). Tout le contrat par tranches — et
  # l'horloge de #1092 qui le borne — vit dans `Transcribable`.

  def mark_ready!(lines:, embeddings: {}, duration_seconds: nil, processing_seconds: nil)
    update!(status: "ready", lines: lines, error_code: nil, error_detail: nil,
            duration_seconds: duration_seconds || self.duration_seconds,
            processing_seconds: processing_seconds)
    rebuild_speakers!(embeddings: embeddings)
    # APRÈS `rebuild_speakers!`, jamais avant : la ligne de notification dit
    # combien de voix restent à attribuer, et elle le dérive des voix qui
    # viennent d'être (re)composées.
    notifier_la_fin!("transcript_ready")
  end

  # `mark_unavailable!`, `mark_failed!` et `failure_key` viennent de
  # `Transcribable` : l'audio reste attaché, le dépôt JSON reste ouvert (D8), et
  # relancer suffira le jour où le volume sera monté.

  # RELANCER après un échec — ou le jour où la chaîne serveur arrive enfin.
  # Descendu du contrôleur de l'écran pour que l'API fasse le même geste : on
  # remet l'état à « en attente », on efface l'échec, le job reprend la main.
  def relancer!
    raise NoAudio unless audio.attached?

    update!(status: "pending", error_code: nil, error_detail: nil)
    TranscriptionJob.perform_later(id)
    self
  end

  # #1110 (ISC-1023) — LA PERSONNE EXTÉRIEURE, créée et attribuée d'un geste.
  # `Contact.trouver_ou_creer_personne!` retrouve avant de créer, `attribuer!`
  # garde la porte. Le hub est celui du TRANSCRIPT, pas `Current.hub` : c'est
  # celui que la garde vérifiera ensuite. Rend le contact.
  def attribuer_contact!(voix, nom:, email: nil)
    # Une seule transaction : si l'attribution est refusée, le contact qu'on
    # vient de créer ne reste pas orphelin dans le carnet du hub.
    contact = transaction do
      cree = Contact.trouver_ou_creer_personne!(hub: hub, nom: nom, email: email)
      voix.attribuer!("contact:#{cree.id}")
      cree
    end
    diffuser
    contact
  end

  private

  # Les trois lignes de « Hey ! » des réunions. Nommées séparément parce
  # qu'elles appellent trois gestes différents : attribuer les voix, relancer,
  # ou déposer un transcript déjà fait.
  def kind_de_notification(issue) = "transcript_#{issue}"

  # ── #1112 (ISC-1031) — LA FIN PRÉVIENT CELUI QUI ATTEND ────────────────────
  #
  # Une transcription court des heures — 2 h 30 pour 1 h 36 d'audio, mesuré en
  # prod le 03/09. Sans ce geste, le seul moyen de savoir où ça en est était de
  # rouvrir la page et de regarder la pastille ; et le 03/09 celle de Michael a
  # échoué DEUX FOIS sans que rien ne le lui dise. L'échec est le cas le plus
  # utile : une transcription qui rate en silence est pire qu'une lente.
  #
  # Trois décisions, et pourquoi.
  #
  # **Du MODÈLE, pas du job.** La règle spine vaut ici comme ailleurs : une
  # transition posée depuis la console (`transcript.mark_failed!(:no_audio)`,
  # ou le ramassage d'un worker mort de #1092) doit prévenir comme celle que le
  # job pose. Le job ne connaît que `Pipeline`, il ne saurait pas couvrir les
  # deux autres portes.
  #
  # **UN destinataire : celui qui a déposé l'audio.** C'est lui qui attend, et
  # lui seul — prévenir tous les participants d'une réunion parce qu'une machine
  # a fini de calculer serait du bruit posté à cinq personnes qui n'ont rien
  # demandé. La décision est écrite dans l'issue et tenue par une probe.
  #
  # **Aucun acteur.** Le serveur a fini de calculer ; ce n'est l'acte de
  # personne, et coller l'avatar du déposant sur la ligne lui ferait croire
  # qu'il s'est écrit à lui-même. `notifications.kinds.transcript_*` porte donc
  # une phrase qui se suffit — même choix que `hub_export_ready`.
  #
  # La garde `saved_change_to_status?` est le CONTRE-DOUBLON : un état terminal
  # reposé sur lui-même (une relance qui retombe sur le même échec, un
  # ramasseur qui repasse) ne re-prévient pas. `deposer_json!` ne passe par
  # aucune de ces portes — le geste est synchrone, la personne est devant son
  # écran — et ne notifie donc rien, par construction plutôt que par exception.
  def notifier_la_fin!(kind, changement: saved_change_to_status?)
    return unless changement

    rec = schedule_entry.recording or return
    rec.notify!(kind: kind, actor: nil, recipients: [ created_by ])
  end

  # Les trois sources de l'union (ISC-1020), avant le tamis de `designatable_ids`
  # — on ne dédoublonne pas ici : la porte le fait (`uniq`), et la faire mentir
  # deux fois n'ajouterait rien.
  def candidate_user_ids
    attended_candidate_ids + schedule_entry.participant_ids + schedule_entry.organizer_ids
  end

  def extrait_pour(etiquette)
    texte = lines.find { |l| l["speaker"] == etiquette }&.dig("text").to_s
    texte.truncate(EXCERPT_LENGTH, separator: " ")
  end

  # Les MAX_TEXT_LENGTH / 2 premiers caractères, le marqueur, les autant
  # derniers. La coupe tombe où elle tombe — au milieu d'une réplique, voire
  # d'un mot : chercher une frontière de ligne donnerait un texte plus joli sans
  # rien changer à ce que Nova en tire, et rendrait la borne approximative.
  def tronquer_au_milieu(texte)
    return texte if texte.length <= MAX_TEXT_LENGTH

    moitie = MAX_TEXT_LENGTH / 2
    [ texte[0, moitie], TRUNCATION_MARKER, texte[-moitie..] ].join("\n")
  end

  # Live (D6, record-level) : l'état du pipeline et le compte des voix
  # attribuées se rejouent chez TOUS les lecteurs de la page. Le HTML est rendu
  # hors requête, donc user-agnostique par construction — comme les notes et les
  # actions. Les affordances qui dépendent du lecteur (modales) vivent dans des
  # frames chargées par utilisateur, jamais dans ce flux.
  def diffuser
    self.class.diffuser(schedule_entry)
  end

  def self.diffuser(entry)
    Turbo::StreamsChannel.broadcast_update_to(
      [ entry, :transcript ],
      target: ActionView::RecordIdentifier.dom_id(entry, :meeting_transcript_stream),
      partial: "schedule_entries/transcripts/stream",
      locals: { entry: entry }
    )
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = schedule_entry&.bucket
end

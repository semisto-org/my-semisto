class Question < ApplicationRecord
  include Recordable

  FREQUENCIES = %w[daily weekly monthly].freeze

  validates :frequency, inclusion: { in: FREQUENCIES }
  # 1051 §3.3 — le rendez-vous a une heure pleine (le job passe une fois par
  # heure) ; 9 h est le défaut historique du job quotidien unique.
  validates :ask_hour, numericality: { only_integer: true, in: 0..23 }

  # 1051 — une question est due à SON heure (fuseau app, jamais l'UTC du
  # système), quand sa cadence est écoulée. La cadence se compare en DATES et
  # non en durées : le tick d'aujourd'hui peut sonner quelques secondes avant
  # l'heure exacte d'hier, et `now - 1.day` sauterait alors un jour sur deux.
  # Une question en pause (§3.6 « Stop asking this question ») n'est jamais
  # due — c'est la pause ADMIN, distincte de l'opt-out personnel. Et depuis
  # #1141, une question dont l'outil ne se montre plus n'est jamais due non
  # plus : la cadence ne décide qu'après `askable?`.
  def due?(now = Time.current)
    return false unless askable?
    return false unless now.hour == ask_hour
    return true if last_asked_at.nil?
    case frequency
    when "daily"   then last_asked_at.to_date < now.to_date
    when "weekly"  then last_asked_at.to_date <= now.to_date - 7
    when "monthly" then last_asked_at.to_date <= (now.to_date << 1)
    end
  end

  # ── #1141 — UNE QUESTION NE SE POSE QUE SI SON OUTIL SE MONTRE ──────────────
  #
  # Michael a masqué Check-ins le 2026-08-03 et a continué de recevoir « Ça va ? »
  # chaque matin jusqu'au 2026-09-06. Le job ne consultait que la cadence. La
  # règle d'affichage vivait pourtant déjà en un seul endroit — `Tool#shown?`,
  # posée là « pour qu'aucun écran n'ait à s'en souvenir » — mais un job n'est
  # pas un écran, et personne ne la lui avait donnée.
  #
  # Elle est APPELÉE, jamais recopiée : la bascule par projet (`enabled`), le
  # masquage produit (`Tool::HIDDEN_KINDS`) et l'extinction par hub
  # (`hubs.disabled_tools`) y sont déjà additionnés une seule fois. Le hub passé
  # est celui du PROJET de la question, jamais `Current.hub` : un job n'a pas de
  # requête, et une question de Wallonie ne se juge pas au réglage du hub qu'un
  # lecteur regarde par ailleurs.
  #
  # S'y ajoutent les deux états qui rendent la question inatteignable : un projet
  # archivé ou à la corbeille ne pose plus rien, et la pause admin (§3.6) est
  # remontée ici — une seule question à poser à la question : « peut-on te
  # poser ? ». La question à la corbeille, elle, est écartée en amont par le
  # `status: "active"` de la requête du job.
  #
  # Ce qui n'entre PAS ici : les opt-outs personnels et Nova. Ils ne disent pas
  # si la question se pose, ils disent À QUI — c'est `asked_members`.
  def askable?
    return false if paused?

    project = recording&.bucket
    return false unless project&.status == "active"

    tool = checkin_tool
    return false if tool.nil?

    tool.shown?(project.hub)
  end

  # L'instance d'outil qui CONTIENT cette question : la racine de sa branche (le
  # Questionnaire) porte le `Tool` par `root_recording_id`. C'est bien l'instance
  # qu'il faut et pas le type — un projet peut porter deux Check-ins, et
  # `enabled` se règle par instance. Repli sur le Check-ins du projet pour une
  # question composée hors de la racine : sans lui, une question orpheline serait
  # jugée sur un outil absent.
  def checkin_tool
    return nil unless recording

    recording.root_recording.tool_instance || recording.bucket.tools.find_by(kind: "questionnaire")
  end

  # People who should be asked this check-in (1051 §3.2/§3.4) : la sélection
  # explicite si elle existe, sinon tous les membres humains du projet —
  # toujours bornée aux membres (une sélection ne fait jamais sortir du
  # projet), jamais Nova/IA (ISC-83), moins les opt-outs personnels (« Stop
  # asking me », ISC-19) qui gagnent sur la sélection.
  def asked_members
    return User.none unless recording&.bucket
    base = recording.bucket.members.where(kind: "human")
    if QuestionParticipant.exists?(question_recording_id: recording.id)
      base = base.where(id: QuestionParticipant.where(question_recording_id: recording.id).select(:user_id))
    end
    opted_out_ids = CheckinOptout.where(question_recording_id: recording.id).select(:user_id)
    base.where.not(id: opted_out_ids)
  end

  # ── Parité interface ↔ API (2026-10-05) — les gestes de l'écran ──────────────
  #
  # Vivaient dans `QuestionsController` : l'API polymorphe posait une question
  # sans heure ni interrogés, et ne savait corriger que son titre.

  # Poser une question dans un questionnaire : cadence (défaut hebdo), heure
  # (défaut 9 h), et — si la clé est fournie — la sélection des interrogés.
  def self.post!(questionnaire, creator:, attrs:)
    attrs = attrs.to_h.with_indifferent_access
    recording = Recording.compose!(
      bucket: questionnaire.bucket, creator: creator, parent: questionnaire,
      recordable: new(frequency: attrs[:frequency].presence || "weekly", ask_hour: attrs[:ask_hour].presence || 9),
      title: attrs[:title]
    )
    recording.recordable.assign_participants!(attrs[:participant_ids]) if attrs.key?(:participant_ids)
    recording
  end

  # 1051 §3.6 — corriger : question, cadence, heure, participants, et la pause
  # admin (« Ne plus poser cette question » / reprise), propriété de la
  # question. Seules les clés PRÉSENTES (et non vides) bougent.
  def revised!(attrs)
    attrs = attrs.to_h.with_indifferent_access
    recording.update!(title: attrs[:title]) if attrs.key?(:title) && attrs[:title].present?
    fields = {}
    fields[:frequency] = attrs[:frequency] if attrs.key?(:frequency) && attrs[:frequency].present?
    fields[:ask_hour]  = attrs[:ask_hour] if attrs.key?(:ask_hour) && attrs[:ask_hour].present?
    fields[:paused]    = ActiveModel::Type::Boolean.new.cast(attrs[:paused]) if attrs.key?(:paused)
    update!(fields) if fields.any?
    assign_participants!(attrs[:participant_ids]) if attrs.key?(:participant_ids)
    recording
  end

  # 1051 §3.2 — la sélection des interrogés. Tous cochés — et rien coché, une
  # question ne peut pas n'interroger personne — = « tout le projet » : on ne
  # matérialise RIEN, la question reste dynamique. Une sélection réduite est
  # matérialisée, bornée aux membres humains du projet — un id étranger est
  # ignoré, jamais une erreur.
  def assign_participants!(ids)
    eligible = recording.bucket.members.where(kind: "human").pluck(:id)
    chosen = Array(ids).compact_blank.map(&:to_i) & eligible
    chosen = [] if chosen.sort == eligible.sort
    QuestionParticipant.transaction do
      QuestionParticipant.where(question_recording_id: recording.id).delete_all
      chosen.each { |uid| QuestionParticipant.create!(question_recording_id: recording.id, user_id: uid) }
    end
  end
end

class Draft < ApplicationRecord
  include PiecesRichesSures # corps riche : pièces triées à l'écriture, quelle que soit la porte
  has_rich_text :body
  KINDS = %w[message document].freeze
  # ISC-159 — miroir des trois modes du bloc « En publiant, prévenir… ».
  NOTIFY_MODES = %w[subscribers selected none].freeze

  belongs_to :user
  belongs_to :hub
  scope_regime :hub # ISC-204
  # ISC-159 — a document draft remembers the Vault it will be posted back into.
  belongs_to :vault_recording, class_name: "Recording", optional: true
  # #787 — son pendant pour les messages. Sans destination enregistrée, une
  # publication différée n'a nulle part où aller : c'est exactement pourquoi le
  # job DÉSARMAIT les brouillons de message au lieu de les publier.
  belongs_to :message_board_recording, class_name: "Recording", optional: true
  # #788 — la catégorie choisie dans le composeur survit à l'enregistrement. Elle
  # n'y survivait pas : le brouillon ne retenait que titre + corps, et publier
  # rendait un message sans catégorie sans jamais dire qu'on l'avait perdue.
  belongs_to :message_category, optional: true

  validates :body, presence: true
  validates :kind, inclusion: { in: KINDS }
  validates :notify_mode, inclusion: { in: NOTIFY_MODES }, allow_nil: true

  # Un brouillon programmé reste un brouillon jusqu'à son échéance : modifiable,
  # annulable. Annuler, c'est effacer une date — il n'y a rien à défaire.
  scope :scheduled, -> { where.not(publish_at: nil) }
  scope :due, ->(at = Time.current) { scheduled.where(publish_at: ..at) }
  # #788 — « Continuer la rédaction… » : les brouillons qui visent CET outil, quel
  # que soit leur genre. Toujours combiné à l'auteur par l'appelant : un brouillon
  # n'appartient qu'à qui l'écrit, il n'a rien à faire en tête de l'écran d'autrui.
  scope :bound_for, ->(recording) {
    where(message_board_recording_id: recording.id).or(where(vault_recording_id: recording.id))
  }

  def document? = kind == "document"
  def message? = kind == "message"
  def scheduled? = publish_at.present?
  def shared? = share_token.present?

  # #789 — le jeton naît quand on demande le lien, pas avant. Idempotent : la
  # même URL est redonnée à chaque fois, sinon un lien déjà envoyé mourrait au
  # deuxième clic sur « Partager ».
  #
  # 24 octets en base64 URL, comme `PublicLink` — assez pour qu'un jeton ne se
  # devine pas. Rien ici n'ouvre l'accès : le jeton dit QUEL brouillon, la garde
  # du contrôleur dit QUI le lit.
  def share!
    update!(share_token: SecureRandom.urlsafe_base64(24)) unless shared?
    share_token
  end

  # L'adresse à donner à relire : la page React, dans le hub du brouillon. `nil`
  # tant que le lien n'a pas été demandé.
  def share_path = shared? ? "/app/drafts/shared/#{share_token}?hub=#{hub_id}" : nil

  # Où ce brouillon retombera une fois publié. Une seule question posée au
  # brouillon, plutôt qu'un `if document?` recopié chez chaque appelant.
  def destination = document? ? vault_recording : message_board_recording

  # #788 — un brouillon d'avant #787 : écrit sans destination, il ne sait pas où
  # retomber. La liste lui redemande son tableau, et lui seul.
  def homeless? = destination.nil?

  # ISC-159 / #787 — publier le brouillon à sa destination. Vit ICI parce que
  # DEUX appelants en ont besoin : le bouton « Publier » et le job d'échéance.
  # Écrite deux fois, la version du job aurait dérivé sans que personne la relise.
  #
  # Elle sert maintenant les DEUX genres. Elle ne servait que le document, et
  # levait `ArgumentError` sur un message — c'est ce qui obligeait le job à
  # désarmer les brouillons de message plutôt qu'à les publier.
  #
  # Renvoie le Recording créé, et détruit le brouillon — un brouillon publié n'a
  # plus de raison d'exister.
  def publish!
    target = destination
    raise ArgumentError, "brouillon sans destination" unless target

    # ISC-47 — l'accès se vérifie AU MOMENT de la publication, pas de la
    # programmation : un auteur retiré du projet entre les deux ne publie pas
    # en son nom dans un projet devenu fermé. Le brouillon est DÉSARMÉ, pas
    # détruit — le contenu appartient à son auteur. La règle est celle de
    # `Project.accessible_to`, écrite une fois (admin / all_access / membre).
    unless Project.accessible_to(user, target.bucket.hub).exists?(id: target.bucket_id)
      update!(publish_at: nil)
      return nil
    end

    recording = Recording.compose!(bucket: target.bucket, creator: user, parent: target,
                                   recordable: (document? ? Document.new : Message.new),
                                   title: title.presence || I18n.t("ui.sans_titre"))
    recording.recordable.update!(body: body&.to_trix_html)
    # #788 — la catégorie retenue au brouillon est celle du message publié. On la
    # revalide contre le projet de destination : un brouillon peut avoir changé de
    # tableau entre-temps, et une catégorie d'un AUTRE projet n'a rien à y faire.
    recording.recordable.categorize!(category_for(target)) if message?
    # Un message publié à l'échéance passe par les MÊMES gestes qu'à la main :
    # ses références sont synchronisées, il est signé, et il prévient.
    recording.sync_references! if message?
    recording.subscribe!(user)
    recording.record_event!(actor: user, action: "created")
    recording.notify!(kind: kind, actor: user, recipients: notify_recipients(recording) - [ user ])
    MySemisto::NouvellesDuMois.envoyer!(recording) if message?
    destroy
    recording
  end

  # ISC-159 — l'heure saisie est celle du HUB, jamais celle du serveur : le
  # conteneur de prod tourne en UTC, et `Date#to_time` y construirait une heure
  # décalée sans rien signaler. `nil` quand la saisie est vide ou illisible.
  # Écrite ici (parité interface ↔ API, 2026-10-05) : les deux composeurs web et
  # l'API la lisent au même endroit.
  def self.publish_time_in(hub, raw)
    return nil if raw.blank?

    ActiveSupport::TimeZone[hub.timezone].parse(raw.to_s)
  rescue ArgumentError
    nil
  end

  # ISC-159 / #787 — enregistrer (et, avec une date, PROGRAMMER) un brouillon
  # depuis un composeur de message ou de document. La destination est retenue :
  # sans elle, le job d'échéance ne saurait pas où publier. Un mode de
  # notification inconnu est ignoré plutôt que refusé, comme au formulaire.
  def self.compose!(user:, hub:, kind:, destination:, title:, body:, publish_at: nil,
                    notify: nil, notify_user_ids: nil)
    attribute = kind.to_s == "document" ? :vault_recording : :message_board_recording
    user.drafts.create!(
      hub: hub, kind: kind, attribute => destination,
      title: title, body: body.to_s, publish_at: publish_at,
      notify_mode: (notify if NOTIFY_MODES.include?(notify.to_s)),
      notify_user_ids: Array(notify_user_ids).map(&:to_i)
    )
  end

  # #788 — la catégorie et le mode de notification lus dans la forme du
  # composeur. La catégorie est revalidée contre le projet de la destination :
  # rien n'empêche une requête de nommer une catégorie d'un autre hub. N'écrit
  # rien : l'appelant sauve (et lit les erreurs de validation).
  def apply_composer_choices(category_id:, notify: nil, notify_user_ids: nil)
    board = message_board_recording
    self.message_category =
      if board && category_id.present?
        chosen = MessageCategory.where(bucket: board.bucket, id: category_id).first
        # « Nouvelles du mois » : réservée aux admins (l'écran ne la propose pas).
        chosen unless MySemisto::NouvellesDuMois.reservee_pour?(chosen, user)
      end
    return if notify.blank?

    self.notify_mode = notify if NOTIFY_MODES.include?(notify.to_s)
    # Seuls les identifiants scalaires comptent : un objet ou une liste imbriquée
    # (paramètres forgés) ne doit pas lever.
    self.notify_user_ids = Array(notify_user_ids).select { _1.is_a?(String) || _1.is_a?(Integer) }.map(&:to_i)
  end

  # La catégorie du brouillon, mais seulement si elle appartient au projet où l'on
  # publie. `nil` sinon — mieux vaut un message sans catégorie qu'un message rangé
  # dans le référentiel d'un autre projet.
  def category_for(target)
    return nil if message_category_id.nil?

    return nil unless message_category && [ message_category.bucket_type, message_category.bucket_id ] == [ target.bucket_type, target.bucket_id ]
    # Revérifiée à l'échéance : qui n'est plus admin ne publie plus de nouvelle.
    return nil if MySemisto::NouvellesDuMois.reservee_pour?(message_category, user)

    message_category
  end

  # #789 — le brouillon désigné par un jeton, ou `nil`. Un jeton vide ne désigne
  # RIEN : sans cette garde, `find_by(share_token: nil)` rendrait le premier
  # brouillon jamais partagé de la base.
  def self.shared_with(token)
    token = token.to_s
    return nil if token.blank?

    find_by(share_token: token)
  end

  # Le mode figé à la programmation, rejoué à l'échéance. Sans mode enregistré on
  # ne prévient personne : mieux vaut un silence qu'un choix pris à la place de
  # l'auteur.
  #
  # « Abonnés » = les abonnés DU PROJET (ISC-148) : sur un recording tout juste
  # composé, le seul abonné est son auteur — viser `recording.subscriptions`
  # ferait de ce mode un silence. Même ensemble que `NotifyChooser#notify_post`,
  # sinon le bloc du composeur annoncerait des visages que l'échéance ignore.
  def notify_recipients(recording)
    case notify_mode
    when "none", nil then []
    when "selected"  then recording.bucket.assignable_users.where(id: notify_user_ids).to_a
    else recording.bucket.notified_members.to_a
    end
  end
end

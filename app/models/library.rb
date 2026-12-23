# frozen_string_literal: true

# Bibliothèque d'un collectif — seau de spine hors projet.
#
# Un dossier, un fichier, un lien ou un document qui vit ici n'appartient à
# AUCUN projet. La racine est un `Vault` ; les enfants s'y rangent comme dans
# le coffre d'un projet, avec le même seau `Library`.
class Library < ApplicationRecord
  belongs_to :hub
  scope_regime :hub
  belongs_to :root_recording, class_name: "Recording", optional: true
  # « Tâches » du collectif : le todoset hors projet, à côté des dossiers.
  belongs_to :todoset_recording, class_name: "Recording", optional: true
  # « Messages » du collectif : le tableau de messages hors projet.
  belongs_to :message_board_recording, class_name: "Recording", optional: true
  has_many :message_categories, as: :bucket, dependent: :destroy
  has_many :recordings, as: :bucket, dependent: :destroy

  validates :hub_id, uniqueness: true

  # Une bibliothèque par hub. Idempotent.
  def self.ensure_for!(hub, creator:)
    return nil if hub.nil?

    find_or_create_by!(hub: hub) do |_library|
      # root created after insert — see ensure_root!
    end.tap { |library| library.ensure_root!(creator) }
  end

  def ensure_root!(creator)
    return root_recording if root_recording&.recordable_type == "Vault"

    root = Recording.compose!(
      bucket: self,
      creator: creator,
      recordable: Vault.new,
      title: I18n.t("bibliotheque.racine", default: "Bibliothèque")
    )
    update!(root_recording: root)
    root
  end

  # Le todoset de la section « Tâches » : listes et tâches qui n'appartiennent à
  # aucun projet. Créé au premier passage, comme la racine des dossiers.
  def ensure_todoset!(creator)
    return todoset_recording if todoset_recording&.recordable_type == "Todoset"

    with_lock do
      reload
      next todoset_recording if todoset_recording&.recordable_type == "Todoset"

      todoset = Recording.compose!(
        bucket: self,
        creator: creator,
        recordable: Todoset.new,
        title: I18n.t("taches_du_collectif.titre", default: "Tâches")
      )
      update!(todoset_recording: todoset)
      todoset
    end
  end

  # Le tableau de la section « Messages » : les messages qui n'appartiennent à
  # aucun projet. Créé au premier passage, comme le todoset.
  def ensure_message_board!(creator)
    return message_board_recording if message_board_recording&.recordable_type == "MessageBoard"

    with_lock do
      reload
      next message_board_recording if message_board_recording&.recordable_type == "MessageBoard"

      board = Recording.compose!(
        bucket: self,
        creator: creator,
        recordable: MessageBoard.new,
        title: I18n.t("messages_du_collectif.titre", default: "Messages")
      )
      update!(message_board_recording: board)
      board
    end
  end

  # La graine des catégories de la section : celle du hub (comme un projet),
  # plus « Veille » et « Nouvelles du mois » (réservée aux admins du hub).
  def seed_message_categories
    graine = hub.seed_message_categories.dup
    [ { emoji: "🔭", name: I18n.t("messages_du_collectif.categories.veille") },
      { emoji: "📣", name: MySemisto::NouvellesDuMois.categorie } ].each do |extra|
      graine << extra unless graine.any? { |c| c[:name].to_s.casecmp?(extra[:name]) }
    end
    graine
  end

  # Même signature que Project#writable_by? — la garde de spine s'y adosse.
  def writable_by?(user) = Bibliotheque.membre_actif?(user, hub)

  # La réciproque, lue par les écrans des tâches (`TachesDuProjet`).
  def read_only_for?(user) = !writable_by?(user)

  # Qui peut-on assigner, prévenir, mentionner : tous les membres actifs du
  # hub, sans restriction (Michael, 2026-12-15). Même rôle que
  # `Project#assignable_users`, la borne de `TodoComposer`.
  def assignable_users = Bibliotheque.membres_actifs(hub).par_nom

  def mentionable_users = Bibliotheque.membres_actifs(hub)

  def people_candidates = assignable_users.to_a

  # Ce que les écrans d'un seau lisent d'un projet : jamais archivé ni gabarit.
  def status = "active"

  def is_template = false

  def is_template? = false

  # Ni type de projet, ni session Academy.
  def kind = nil

  def academy? = false

  def hq? = false

  def name = I18n.t("bibliotheque.nom", default: "Bibliothèque")
end

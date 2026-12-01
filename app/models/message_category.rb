# Une catégorie de message board — le référentiel qui remplace la chaîne libre.
#
# Portée : le PROJET, pas le board. Un projet n'a qu'un message board, et rattacher
# au projet évite qu'archiver puis réinstaller l'outil vide le référentiel.
#
# Les cinq catégories de Basecamp, relevées le 2026-08-01, servent de graine à un
# nouveau projet : 📢 Annonce · ✨ Pour info · ❤️ Des nouvelles · 💡 Proposition ·
# 👋 Question. Rendues en FR d'après le design, jamais l'anglais verbatim.
class MessageCategory < ApplicationRecord
  belongs_to :bucket, class_name: "Project"
  has_many :messages, dependent: :nullify

  validates :name, presence: true, uniqueness: { scope: :bucket_id, case_sensitive: false }

  scope :ordered, -> { order(:position, :name) }

  DEFAULTS = [
    { emoji: "📢", key: "annonce" },
    { emoji: "✨", key: "pour_info" },
    { emoji: "❤️", key: "des_nouvelles" },
    { emoji: "💡", key: "proposition" },
    { emoji: "👋", key: "question" }
  ].freeze

  # Les cinq d'origine, rendues. Servent quand le hub n'a rien décidé.
  def self.coded_defaults
    DEFAULTS.map { |cat| { emoji: cat[:emoji], name: I18n.t("message_categories.defaults.#{cat[:key]}") } }
  end

  # Amorce le référentiel d'un projet qui n'en a pas encore. Idempotent : appelée
  # à l'ouverture du board, elle ne fait rien si des catégories existent déjà —
  # y compris celles reprises des anciennes valeurs libres.
  #
  # La graine vient du HUB (« Change message categories ») : c'est là qu'on décide
  # une fois ce que porteront les prochains projets.
  def self.seed_defaults!(bucket)
    return if where(bucket: bucket).exists?

    bucket.hub.seed_message_categories.each_with_index do |cat, i|
      create!(bucket: bucket, emoji: cat[:emoji], name: cat[:name], position: i)
    end
  end

  # ── Parité interface ↔ API (2026-10-05) — les gestes de l'écran ──────────────

  # Une nouvelle catégorie se range EN FIN de référentiel. Renvoie la catégorie,
  # sauvée ou non : l'appelant lit ses erreurs (nom vide, doublon).
  def self.append(bucket, attrs)
    position = (where(bucket: bucket).maximum(:position) || -1) + 1
    category = new(attrs.to_h.merge(bucket: bucket, position: position))
    category.save
    category
  end

  # Renommer : le miroir `messages.category` suit, sinon les messages
  # garderaient l'ancien mot et le référentiel mentirait. Renvoie le booléen
  # d'`update`.
  def rename(attrs)
    return false unless update(attrs.to_h)

    messages.update_all(category: name)
    true
  end

  # Supprimer : `dependent: :nullify` détache les messages ; on efface aussi le
  # miroir, sinon la pastille afficherait une catégorie qui n'existe plus.
  def discard!
    messages.update_all(category: nil)
    destroy!
  end

  # « 📢 Annonce » — l'emoji est facultatif, le nom ne l'est pas.
  def label = [ emoji.presence, name ].compact.join(" ")
end

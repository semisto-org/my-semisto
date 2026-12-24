# Une catégorie de message board — le référentiel qui remplace la chaîne libre.
#
# Portée : le PROJET, pas le board. Un projet n'a qu'un message board, et rattacher
# au projet évite qu'archiver puis réinstaller l'outil vide le référentiel.
#
# Les cinq catégories de Basecamp, relevées le 2026-08-01, servent de graine à un
# nouveau projet : 📢 Annonce · ✨ Pour info · ❤️ Des nouvelles · 💡 Proposition ·
# 👋 Question. Rendues en FR d'après le design, jamais l'anglais verbatim.
class MessageCategory < ApplicationRecord
  # Un projet, ou la Bibliothèque du hub (la section « Discussions » du collectif).
  belongs_to :bucket, polymorphic: true
  has_many :messages, dependent: :nullify

  validates :name, presence: true, uniqueness: { scope: %i[bucket_type bucket_id], case_sensitive: false }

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

    graine = bucket.respond_to?(:seed_message_categories) ? bucket.seed_message_categories : bucket.hub.seed_message_categories
    graine.each_with_index do |cat, i|
      create!(bucket: bucket, emoji: cat[:emoji], name: cat[:name], position: i)
    end
  end

  # ── Parité interface ↔ API (2026-10-05) — les gestes de l'écran ──────────────

  # « Nouvelles du mois » est réservée aux admins du hub (règle #1807) : la poser, la renommer ou la
  # supprimer au QG touche l'accueil et la boîte de TOUS les membres. Les catégories n'étant pas des
  # recordables, c'est ICI que la règle vit : l'écran v1 et l'API passent par les trois gestes
  # ci-dessous, qui exigent `by:` (une personne, ou `SYSTEME` pour une graine ou un banc, sans garde).
  class Reserved < StandardError; end
  SYSTEME = :systeme

  def self.garde_reservee!(bucket, name, by)
    return if by == SYSTEME

    raise Reserved if MySemisto::NouvellesDuMois.reservee_pour?(new(bucket: bucket, name: name), by)
  end

  # Une nouvelle catégorie se range EN FIN de référentiel. Renvoie la catégorie,
  # sauvée ou non : l'appelant lit ses erreurs (nom vide, doublon). Lève `Reserved`
  # pour « Nouvelles du mois » au QG, hors admin du hub.
  def self.append(bucket, attrs, by:)
    garde_reservee!(bucket, attrs.to_h.with_indifferent_access[:name], by)
    position = (where(bucket: bucket).maximum(:position) || -1) + 1
    category = new(attrs.to_h.merge(bucket: bucket, position: position))
    category.save
    category
  end

  # Renommer : le miroir `messages.category` suit, sinon les messages
  # garderaient l'ancien mot et le référentiel mentirait. Renvoie le booléen
  # d'`update`.
  def rename(attrs, by:)
    # Ni renommer cette catégorie si elle est réservée, ni en prendre le nom.
    self.class.garde_reservee!(bucket, name_was, by)
    self.class.garde_reservee!(bucket, attrs.to_h.with_indifferent_access.fetch(:name, name), by)
    return false unless update(attrs.to_h)

    messages.update_all(category: name)
    true
  end

  # Supprimer : `dependent: :nullify` détache les messages ; on efface aussi le
  # miroir, sinon la pastille afficherait une catégorie qui n'existe plus.
  def discard!(by:)
    self.class.garde_reservee!(bucket, name, by)
    messages.update_all(category: nil)
    destroy!
  end

  # « 📢 Annonce » — l'emoji est facultatif, le nom ne l'est pas.
  def label = [ emoji.presence, name ].compact.join(" ")
end

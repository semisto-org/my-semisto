# « Mes boosts » (ISC-188, #1040) : les boosts que d'autres ont donnés sur ce
# que j'ai créé dans le hub courant (recordings, lignes de chat, messages de
# ping), groupés par journée puis par élément boosté. Écrit une fois, lu par
# l'écran v1 (`BoostsController#index`) et par l'API de l'écran v2
# (`Api::V1::MyBoostsController`).
class MesBoosts
  # Les chemins v1 de l'élément boosté (`boostable_path`), hors d'une vue :
  # le savoir de routage de la frise (`ActivityHelper`), comme `MonActivite`.
  class Chemins
    include Rails.application.routes.url_helpers
    include ActionView::RecordIdentifier
    include ActivityHelper
    include BoostsHelper
  end

  # Les journées, la plus récente d'abord : [[date, [boosts d'un élément, …]], …].
  # Dans une journée, les cartes et leurs boosts restent du plus récent au plus
  # ancien : la requête trie en `created_at: :desc` et `group_by` garde l'ordre
  # de première apparition.
  def self.jours(user, hub)
    boosts = recus(user, hub).to_a
    precharger_les_cibles(boosts)
    boosts.group_by { |b| b.created_at.to_date }
          .sort_by { |date, _| date }
          .reverse
          .map { |date, of_the_day| [ date, cartes_du_jour(of_the_day) ] }
  end

  # Les boosts qui tombent sur ce que la personne a créé, dans le hub : ses
  # recordings visibles, ses lignes de chat, ses messages de ping. Ses propres
  # boosts sont exclus.
  def self.recus(user, hub)
    visible = Recording.visible_to(user, hub)
    recording_ids = visible.where(creator: user).pluck(:id)
    chat_line_ids = CampfireLine.joins(campfire: :recording).merge(visible).where(creator: user).pluck(:id)
    ping_message_ids = PingMessage.joins(:ping_conversation)
                                  .where(ping_conversations: { hub_id: hub.id })
                                  .where(creator: user).pluck(:id)

    Boost.where(boostable_type: "Recording", boostable_id: recording_ids)
         .or(Boost.where(boostable_type: "CampfireLine", boostable_id: chat_line_ids))
         .or(Boost.where(boostable_type: "PingMessage", boostable_id: ping_message_ids))
         .where.not(booster: user)
         .includes(:booster, :boostable)
         .order(created_at: :desc)
  end

  # Un paquet de boosts par élément boosté. La clé est le COUPLE (type, id) et
  # non l'objet : deux boosts sur le même élément ne partagent pas forcément la
  # même instance Ruby.
  def self.cartes_du_jour(boosts)
    boosts.group_by { |b| [ b.boostable_type, b.boostable_id ] }.values
  end

  # LE PRÉCHARGEMENT DES CIBLES, par type (`boostable` est polymorphe : un
  # `includes` imbriqué est refusé). Le nombre de requêtes suit le nombre de
  # types présents, jamais le nombre de cartes.
  CORPS_RICHES = %i[rich_text_body rich_text_notes].freeze

  def self.precharger_les_cibles(boosts)
    targets = boosts.map(&:boostable).compact
    recordings = targets.grep(Recording)

    precharger(recordings, [ :bucket, :parent, :recordable ])
    precharger(targets.grep(CampfireLine), campfire: :recording)
    precharger(targets.grep(PingMessage), :ping_conversation)
    recordings.filter_map(&:recordable).group_by(&:class).each do |klass, batch|
      precharger(batch, CORPS_RICHES.select { |name| klass.reflect_on_association(name) })
    end
  end

  def self.precharger(records, associations)
    return if records.empty? || Array(associations).empty?

    ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call
  end
end

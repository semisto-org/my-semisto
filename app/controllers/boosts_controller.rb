class BoostsController < ApplicationController
  before_action :require_hub

  # ISC-188 — "Vous avez des 🚀 Boosts !" : every boost given to the current
  # user's recordings (and their chat/ping messages), grouped by date. Reached
  # via the Basecamp menu / Shift+O / the bottom-left profile menu.
  #
  # #1040 — DEUX niveaux de groupement, pas un : la journée, puis l'ÉLÉMENT
  # boosté. Trois personnes qui boostent le même message faisaient trois lignes
  # qui se répétaient ; elles font maintenant une carte et trois pastilles.
  # L'ordre — le plus récent d'abord, dans les journées comme dans les cartes —
  # tient tout seul : `boosts_for_current_user` trie déjà en `created_at: :desc`
  # et `group_by` conserve l'ordre de première apparition.
  def index
    boosts = boosts_for_current_user.to_a
    precharger_les_cibles(boosts)

    @groups = boosts.group_by { |b| b.created_at.to_date }
                    .sort_by { |date, _| date }
                    .reverse
                    .map { |date, du_jour| [ date, cartes_du_jour(du_jour) ] }
  end

  # ISC-183/184 — boost a recording with an emoji and/or short text. No length
  # cap (ISC-185). Default 🙌 when the user just taps the 🚀 button with no
  # explicit content.
  def create
    # #1170 (ISC-1072) — la résolution s'élargit, le REFUS se déplace au modèle.
    # Sans ça, booster un élément d'un projet qu'on lit répondrait 404 (« ça
    # n'existe pas ») alors qu'on vient de le lire à l'écran. `Boost` inclut
    # `ProjectWriteGuarded` : la réponse est un 403 franc.
    recording = openable_recordings.find(params[:recording_id])
    recording.boost!(booster: Current.user, content: boost_content)
    redirect_back fallback_location: root_path
  end

  # ISC-186 — remove your OWN boost only ("Remove" 🗑️). Forbidden on someone
  # else's; not found if it points outside the active hub.
  def destroy
    boost = Boost.where(boostable_type: "Recording").find(params[:id])
    return head :forbidden unless boost.removable_by?(Current.user)
    return head :not_found unless recording_in_hub?(boost.boostable_id)

    boost.destroy!
    redirect_back fallback_location: root_path
  end

  private

  # Boost = emoji et/ou texte court, plafonné à 16 caractères (décision Michael
  # 2026-06-30 ; cf. Boost::MAX_LENGTH). Tronqué ici pour qu'aucun chemin (UI ou
  # API) ne fasse échouer la validation.
  def boost_content
    (params[:content].to_s.strip.presence || "🙌")[0, Boost::MAX_LENGTH]
  end

  def recording_in_hub?(recording_id)
    visible_recordings.exists?(id: recording_id)
  end

  # Boosts landing on anything the current user created, within the active hub:
  # recordings, plus their off-spine chat/ping messages. Excludes self-boosts.
  def boosts_for_current_user
    recording_ids = visible_recordings.where(creator: Current.user).pluck(:id)
    chat_line_ids = CampfireLine.joins(campfire: :recording)
                                .merge(visible_recordings)
                                .where(creator: Current.user).pluck(:id)
    ping_message_ids = PingMessage.joins(:ping_conversation)
                                  .where(ping_conversations: { hub_id: current_hub.id })
                                  .where(creator: Current.user).pluck(:id)

    Boost.where(boostable_type: "Recording", boostable_id: recording_ids)
         .or(Boost.where(boostable_type: "CampfireLine", boostable_id: chat_line_ids))
         .or(Boost.where(boostable_type: "PingMessage", boostable_id: ping_message_ids))
         .where.not(booster: Current.user)
         .includes(:booster, :boostable)
         .order(created_at: :desc)
  end

  # Les cartes d'une journée : un paquet de boosts par élément boosté. La clé est
  # le COUPLE (type, id) et non l'objet lui-même — deux boosts sur le même
  # élément ne partagent pas forcément la même instance Ruby, et grouper par
  # objet rendrait alors deux cartes identiques, ce qui est précisément le défaut
  # qu'on répare.
  def cartes_du_jour(boosts)
    boosts.group_by { |b| [ b.boostable_type, b.boostable_id ] }.values
  end

  # LE PRÉCHARGEMENT DES CIBLES. `includes(:boostable)` ramène l'objet boosté et
  # rien de plus : le titre d'un recording vient de son recordable, son extrait
  # du corps riche de ce recordable, son lien de repli de son bucket, et le salon
  # d'une ligne de chat de son propre recording. Sans ces lots, chaque carte
  # coûtait ses requêtes — une page de trente boosts en faisait plus de cent.
  #
  # Des `Preloader` plutôt qu'un `includes` imbriqué : `boostable` est POLYMORPHE,
  # et `includes(boostable: :bucket)` est refusé par Rails (il ne sait pas sous
  # quelle table descendre). On charge donc PAR TYPE, une fois chacun — le nombre
  # de requêtes suit le nombre de types présents, jamais le nombre de cartes.
  def precharger_les_cibles(boosts)
    cibles = boosts.map(&:boostable).compact
    recordings = cibles.grep(Recording)

    precharger(recordings, [ :bucket, :parent, :recordable ])
    precharger(cibles.grep(CampfireLine), campfire: :recording)
    precharger(cibles.grep(PingMessage), :ping_conversation)
    precharger_les_corps(recordings.filter_map(&:recordable))
  end

  # Le corps riche vit dans `action_text_rich_texts`, une table à part : le lire
  # sur trente recordables, c'est trente requêtes de plus. Le préchargement se
  # fait par CLASSE, parce que le nom de l'association diffère selon l'outil
  # (`body` sur un message, `notes` sur une to-do) et qu'une association ne se
  # précharge que sur les objets qui la portent.
  CORPS_RICHES = %i[rich_text_body rich_text_notes].freeze

  def precharger_les_corps(recordables)
    recordables.group_by(&:class).each do |klass, lot|
      assocs = CORPS_RICHES.select { |nom| klass.reflect_on_association(nom) }
      precharger(lot, assocs)
    end
  end

  def precharger(records, associations)
    return if records.empty? || Array(associations).empty?

    ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call
  end
end

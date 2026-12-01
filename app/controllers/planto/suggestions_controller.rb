# ISC-803/804, ISC-1491→1502 — le guichet des propositions de Nova.
#
# Nova documente SUR PREUVES (Planto::Documenter) : demander lance une
# documentation, la fiche la suit en direct, et chaque proposition arrive avec
# sa source et l'extrait qui la justifie. L'espace « À valider » (index)
# rassemble tout ce qui attend un humain. Lire est ouvert à tous — c'est la
# transparence du travail en cours ; demander et trancher exigent le grant
# `planto`, parce que trancher engage le catalogue.
class Planto::SuggestionsController < Planto::BaseController
  before_action :require_planto_grant!, except: :index

  # Garde-fou : une salve depuis le tableur ne dépasse jamais ce nombre de fiches
  # (la borne vit au modèle, que l'API applique aussi).
  BATCH_CAP = Plant::DocumentationBatch::SELECTION_CAP
  PAGE_SIZE = 40

  def index
    scope = filtered(Plant::Suggestion.pending)
    @counts = { all: Plant::Suggestion.pending.count,
                fill: Plant::Suggestion.pending.where(kind: "fill").count,
                correction: Plant::Suggestion.pending.where(kind: "correction").count }
    @confident_count = scope.confident.count
    @total = scope.count
    @page = [ params[:page].to_i, 1 ].max
    # Groupées par fiche : on relit une plante d'un coup d'œil, pas une ligne
    # de tableur. Les fiches les plus sûres d'abord — c'est là qu'on avance vite.
    species_ids = scope.where(target_type: "Plant::Species")
                       .group(:target_id).order(Arel.sql("MAX(confidence) DESC NULLS LAST"), :target_id)
                       .offset((@page - 1) * PAGE_SIZE).limit(PAGE_SIZE).pluck(:target_id)
    @species_count = scope.where(target_type: "Plant::Species").distinct.count(:target_id)
    by_species = scope.where(target_id: species_ids, target_type: "Plant::Species")
                      .order(Arel.sql("confidence DESC NULLS LAST"), :field).to_a.group_by(&:target_id)
    species = Plant::Species.where(id: species_ids).includes(:genus).index_by(&:id)
    @groups = species_ids.filter_map { |id| species[id] && [ species[id], by_species[id] ] }
    @batches = Plant::DocumentationBatch.active.includes(:requested_by).order(created_at: :desc).to_a
  end

  def create
    species = Plant::Species.find(params[:species_id])
    documentation = Plant::Documentation.enqueue!(species, requested_by: Current.user)
    redirect_to planto_species_path(species, anchor: "nova-documentation"),
                notice: t(documentation ? "planto.suggestions.requested" : "planto.suggestions.already_running")
  end

  # ISC-805 — Nova en lot depuis la sélection du tableur.
  def batch
    scope, label = Plant::DocumentationBatch.perimeter("selection", ids: params[:ids])
    batch = Plant::DocumentationBatch.launch!(scope, kind: "selection", requested_by: Current.user, label: label)
    redirect_to planto_species_index_path(request.query_parameters),
                notice: t("planto.suggestions.batch_requested", count: batch&.total.to_i)
  end

  def accept
    suggestion = Plant::Suggestion.pending.find(params[:id])
    suggestion.accept!(by: Current.user)
    redirect_back_or_to planto_species_path(suggestion.target), notice: t("planto.suggestions.accepted")
  rescue ActiveRecord::RecordInvalid
    redirect_back_or_to planto_species_path(suggestion.target), alert: t("planto.suggestions.invalid")
  end

  def reject
    suggestion = Plant::Suggestion.pending.find(params[:id])
    suggestion.reject!(by: Current.user)
    redirect_back_or_to planto_species_path(suggestion.target), notice: t("planto.suggestions.rejected")
  end

  # ISC-1501 — tout accepter au-dessus du seuil, dans le filtre courant. Chaque
  # acceptation passe par `accept!` : même écriture, même Event au nom du
  # relecteur qu'un clic sur « Accepter ». Une valeur que la fiche refuse reste
  # en attente, comptée à part.
  def accept_confident
    accepted, refused = Plant::Suggestion.accept_confident!(filtered(Plant::Suggestion.pending), by: Current.user)
    message = t("planto.suggestions.accepted_confident", count: accepted)
    message += " #{t('planto.suggestions.refused_confident', count: refused)}" if refused.positive?
    redirect_to planto_suggestions_path(filter_params), notice: message
  end

  private

  def filter_params = params.permit(:field, :kind).to_h.compact_blank

  def filtered(scope) = scope.merge(Plant::Suggestion.filtered(field: params[:field], kind: params[:kind]))
end

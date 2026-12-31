# Administratif › Catégories (Michael, 2026-10-22 : « l'utilisateur administratif
# doit pouvoir gérer les catégories de dépenses et recettes »). Le référentiel
# `FinanceCategory` du hub, géré par qui a le grant `administratio` :
#   • créer, renommer (les pièces suivent), changer de côté, ordonner ;
#   • archiver / réactiver (sortie des listes de saisie, rien ne bouge) ;
#   • supprimer : sans pièce, directement ; avec des pièces, en choisissant la
#     catégorie qui les reçoit (une pièce d'exercice clôturé garde son libellé,
#     la catégorie est alors archivée) ;
#   • les libellés tapés sur des pièces mais absents de la liste (« hors liste »)
#     s'ajoutent à la liste ou se rattachent à une catégorie existante.
class Administratio::FinanceCategoriesController < Administratio::BaseController
  before_action :set_category, only: %i[update destroy move]

  # Le référentiel est en React (`/app/administration/categories`) ; ajouter, renommer,
  # ordonner, archiver, supprimer et rattacher (POST, PATCH, DELETE) restent ici.
  def index = redirects_to_react

  def create
    current_hub.add_finance_category!(label: category_params[:label], kind: category_params[:kind])
    redirect_to administratio_finance_categories_path, notice: t("flash.finance_categories.added")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to administratio_finance_categories_path, alert: e.record.errors.full_messages.to_sentence
  end

  def update
    outcome = @category.modify!(category_params)
    key = if category_params.key?(:enabled) && !category_params.key?(:label)
      @category.enabled? ? "restored" : "archived"
    else
      "updated"
    end
    redirect_to administratio_finance_categories_path, notice: notice_for(outcome, key)
  rescue ActiveRecord::RecordInvalid => e
    redirect_to administratio_finance_categories_path, alert: e.record.errors.full_messages.to_sentence
  end

  def destroy
    replacement = current_hub.finance_categories.find_by(id: params[:replace_with])
    outcome = @category.remove!(replacement: replacement)
    redirect_to administratio_finance_categories_path, notice: notice_for(outcome, outcome.result.to_s)
  rescue ActiveRecord::RecordInvalid => e
    redirect_to administratio_finance_categories_path, alert: e.record.errors.full_messages.to_sentence
  end

  def move
    @category.move!(params[:direction])
    redirect_to administratio_finance_categories_path(anchor: "categorie-#{@category.id}")
  end

  # Un libellé hors liste rejoint une catégorie existante : ses pièces la reçoivent.
  def merge
    target = current_hub.finance_categories.find(params[:into])
    outcome = FinanceCategory.reassign_records!(current_hub, from: params[:from].to_s, to: target.label)
    redirect_to administratio_finance_categories_path, notice: notice_for(outcome, "merged", label: target.label)
  end

  private

  def set_category
    @category = current_hub.finance_categories.find(params[:id])
  end

  def category_params
    params.require(:finance_category).permit(:label, :kind, :enabled)
  end

  # « Catégorie renommée. 12 pièces suivent ; 3 pièces d'un exercice clôturé
  # gardent l'ancien libellé. »
  def notice_for(outcome, key, **opts)
    sentences = [ t("administratio.finance_categories.flash.#{key}", **opts) ]
    sentences << t("administratio.finance_categories.flash.moved", count: outcome.moved) if outcome.moved.positive?
    sentences << t("administratio.finance_categories.flash.kept", count: outcome.kept) if outcome.kept.positive?
    sentences.join(" ")
  end
end

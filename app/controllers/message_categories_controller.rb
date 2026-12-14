# « Modifier les catégories… » — leur écran d'édition, relevé le 2026-08-01 au bout
# de la rangée de catégories du message board.
#
# Chez nous la catégorie était une chaîne libre : on ne pouvait ni la renommer
# (il aurait fallu rouvrir chaque message), ni la supprimer, ni lui donner un
# emoji. C'est ce qui manquait pour qu'un référentiel soit un référentiel.
#
# Qui peut éditer : tout membre du projet, comme chez eux. Les catégories sont un
# vocabulaire d'équipe, pas un réglage d'administration.
class MessageCategoriesController < ApplicationController
  before_action :require_hub
  before_action :load_board

  def index
    # L'écran des catégories du projet vit dans l'app React (`RedirectionReact`), sauf pour une session Academy, un
    # outil éteint, la prise d'identité et `?ancienne=1`.
    return if redirige_outil_vers_react(@board)

    MessageCategory.seed_defaults!(@board.bucket)
    @categories = MessageCategory.where(bucket: @board.bucket).ordered.to_a
    @category = MessageCategory.new
  end

  def create
    category = MessageCategory.append(@board.bucket, category_params, by: Current.user)
    if category.persisted?
      redirect_to message_board_categories_path(@board), notice: t("flash.message_categories.created")
    else
      redirect_to message_board_categories_path(@board), alert: category.errors.full_messages.to_sentence
    end
  end

  def update
    category = scoped.find(params[:id])
    # Le miroir `messages.category` suit le renommage (`MessageCategory#rename`).
    if category.rename(category_params, by: Current.user)
      redirect_to message_board_categories_path(@board), notice: t("flash.message_categories.updated")
    else
      redirect_to message_board_categories_path(@board), alert: category.errors.full_messages.to_sentence
    end
  end

  def destroy
    category = scoped.find(params[:id])
    # Les messages sont détachés, miroir compris (`MessageCategory#discard!`).
    category.discard!(by: Current.user)
    redirect_to message_board_categories_path(@board), notice: t("flash.message_categories.deleted")
  end

  rescue_from MessageCategory::Reserved do
    redirect_to message_board_categories_path(@board), alert: t("flash.message_categories.reserved")
  end

  private

  def load_board = @board = visible_recording!("MessageBoard", params[:message_board_id])

  def scoped = MessageCategory.where(bucket: @board.bucket)

  def category_params = params.require(:message_category).permit(:name, :emoji)
end

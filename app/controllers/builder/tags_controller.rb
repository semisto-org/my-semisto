# ISC-1150 (#1183) — L'ÉCRAN DES ÉTIQUETTES DU HUB PRODUIT.
#
# Le vocabulaire du Builder se range ici : combien de demandes portent chaque
# mot, comment le renommer, comment le retirer. Les `Tag` sont ceux du hub
# produit — jamais ceux du hub courant : le Builder est un produit unique (D1),
# son vocabulaire l'est aussi.
#
# SUPPRIMER DÉTACHE, ÇA NE TOUCHE PAS AUX DEMANDES (règle du projet : toute
# destruction confirme, et elle dit son prix). Le décompte affiché dans la
# modale EST ce prix : « 7 demandes perdront cette étiquette ».
class Builder::TagsController < Builder::BaseController
  before_action :require_builder_grant!, only: %i[update destroy]

  def index
    @tags = tags_du_hub_produit
  end

  def update
    tag = tag!(params[:id])
    nom = params[:name].to_s.strip.squeeze(" ")
    if nom.blank? || !tag.update(name: nom)
      redirect_to builder_tags_path, alert: t("builder.tags.rename_failed")
    else
      redirect_to builder_tags_path, notice: t("builder.tags.renamed", name: tag.name)
    end
  rescue ActiveRecord::RecordInvalid
    redirect_to builder_tags_path, alert: t("builder.tags.rename_failed")
  end

  def destroy
    tag = tag!(params[:id])
    nom = tag.name
    # `destroy` suffit : `BuilderRequestTag` n'a aucun `dependent` vers la
    # demande, et la FK part avec la ligne de jointure. Les demandes, elles, ne
    # bougent pas d'un iota — c'est tout ce que « détacher » veut dire.
    tag.destroy!
    redirect_to builder_tags_path, notice: t("builder.tags.deleted", name: nom)
  end

  private

  def tag!(id) = Tag.where(hub_id: Hub.product!.id).find(id)

  # `left_joins` et non `joins` : un tag qui ne sert plus DOIT rester visible
  # ici, c'est même le seul endroit où l'on peut le supprimer.
  def tags_du_hub_produit
    Tag.where(hub_id: Hub.product!.id)
       .left_joins(:builder_request_tags)
       .group("tags.id").order("tags.name")
       .select("tags.*, COUNT(builder_request_tags.id) AS demandes_count")
  end
end

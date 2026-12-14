class CardTablesController < ApplicationController
  before_action :require_hub

  def show
    @table = visible_recording!("CardTable", params[:id])
    # Le tableau vit dans l'app React (`RedirectionReact`, avec son filtre), sauf pour une session Academy, un
    # outil éteint, la prise d'identité et `?ancienne=1` (la page que mesurent les sondes des lentilles).
    return if redirige_outil_vers_react(@table)

    @columns = @table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at)
    @filter = params[:filter].presence # distinct from the shell's global ?q search
    # ISC-134/364 — les cartes sont filtrées ICI, une fois, et groupées par colonne :
    # la mise en page (masquer les colonnes vides) et les compteurs lisent alors le
    # MÊME résultat que les colonnes. Le filtre ignore les accents en réutilisant
    # `AccentInsensitive#ilike_unaccent`, déjà employé par la recherche globale —
    # « grece » trouve « Grèce », dans les deux sens.
    cards = Recording.where(parent_id: @columns.map(&:id), recordable_type: "Card").active
    cards = cards.where(*Recording.ilike_unaccent("recordings.title", @filter)) if @filter
    @cards_by_column = cards.includes(:recordable).order(:position, :created_at).group_by(&:parent_id)
    # ISC-363 — combien de colonnes de ce tableau sont archivées ? Le lien vers les
    # archivés du projet ne s'affiche que s'il y a quelque chose à y voir.
    @archived_columns = @table.children.where(recordable_type: "CardColumn", status: "archived").count
    # ISC-123/124 — après « Enregistrer et nouvelle », le tableau rouvre la modale
    # d'ajout sur cette colonne. Vérifié dans le hub : `add_to` vient de l'URL.
    @add_to = @columns.find_by(id: params[:add_to])
  end
end

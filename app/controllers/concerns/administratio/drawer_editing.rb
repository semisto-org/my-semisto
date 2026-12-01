# Administratif (2026-11-01, Michael) — modifier une donnée DANS le panneau
# latéral (turbo-frame `document_modal`), sans quitter le tableau : « quand on
# modifie la donnée, ça se passe aussi dans le drawer, ce qui permet de
# facilement revenir au tableau ».
#
# Le mécanisme est générique, pour tous les tableaux Administratif :
#
#   - un lien vers `edit` avec `data: { turbo_frame: "document_modal" }` ouvre le
#     formulaire dans le panneau ; la vue `edit` choisit son rendu avec
#     `drawer_request?` et s'habille de `administratio/drawer_form` (en-tête,
#     retour à la fiche, ×, barre d'enregistrement collée en bas) ;
#   - le formulaire, dans la frame, s'y soumet tout seul ; refusé (422), il
#     revient dans le panneau avec ses erreurs ;
#   - enregistré, `render_drawer_saved` répond en turbo_stream : la RANGÉE du
#     tableau est redessinée sur place, le panneau revient à la FICHE à jour,
#     et la région `liste-annonce` le dit aux lecteurs d'écran.
#
# Le contrôleur fournit `drawer_row_stream(record)` (par défaut : la rangée
# `dom_id(record, :rangee)` du partiel `rangee`, avec `rangee_locals`) et
# appelle `render_drawer_saved(record, show_template)` après la sauvegarde.
# Les paramètres que la rangée de la page appelante attend (ex. la variante
# « sans fournisseur » de la fiche fournisseur) arrivent par `data-drawer-params`
# sur la rangée, que le contrôleur Stimulus `drawer-form` ajoute à l'envoi.
module Administratio::DrawerEditing
  extend ActiveSupport::Concern

  DRAWER_FRAME = "document_modal"

  included do
    helper_method :drawer_request?
  end

  private

  def drawer_request?
    request.headers["Turbo-Frame"] == DRAWER_FRAME
  end

  def render_drawer_saved(record, show_template)
    @drawer_saved = true # la fiche le dit, le temps d'un regard
    streams = [
      drawer_row_stream(record),
      turbo_stream.replace(DRAWER_FRAME, html: render_to_string(template: show_template, formats: [ :html ], layout: false)),
      turbo_stream.update("liste-annonce", t("administratio.drawer.saved"))
    ]
    render turbo_stream: streams.compact
  end

  def drawer_row_stream(record)
    locals = rangee_locals(record).merge(courante: true, sans_fournisseur: params[:sans_fournisseur].present?)
    turbo_stream.replace(helpers.dom_id(record, :rangee), partial: "rangee", locals: locals)
  end
end

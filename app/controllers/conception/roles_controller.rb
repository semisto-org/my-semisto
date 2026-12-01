module Conception
  # 7b.4-V1 T7b (ISC-503) — la bascule de rôle de session : Éditeur / Lecteur.
  # Un état de SESSION, pas une permission : le lecteur consulte (et commente),
  # l'éditeur trace et compose. Le « viewer porteur de projet » du prototype
  # rejoint D8 (My Semisto, V1.x).
  #
  # #1059 (ISC-950) — UN NON-MEMBRE EST LECTEUR D'OFFICE ET NE PEUT PAS EN SORTIR.
  # Sans cette garde, la bascule serait la porte dérobée de tout le lot : le
  # coordinateur se déclarerait Éditeur et retrouverait les trente-cinq gestes que
  # `ensure_editor!` vient de lui fermer. Le mécanisme du rôle est réutilisé, pas
  # doublé — c'est pour ça qu'il ne restait qu'un seul verrou à poser.
  class RolesController < BaseController
    def update
      design = hub_design_projects.find(params.require(:design_id))
      return unless ensure_project_member!(design.id)

      readers = Array(session[:conceptio_reader_designs]).map(&:to_i)
      if params[:role] == "reader"
        session[:conceptio_reader_designs] = (readers + [ design.id ]).uniq
        notice = t("conceptio.editor.roles.now_reader")
      else
        session[:conceptio_reader_designs] = readers - [ design.id ]
        notice = t("conceptio.editor.roles.now_editor")
      end
      redirect_back fallback_location: project_conception_editor_path(design), notice: notice
    end
  end
end

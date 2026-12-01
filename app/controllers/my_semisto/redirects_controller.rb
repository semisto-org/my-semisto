module MySemisto
  # ISC-210.1 — catch-all du host dédié : toute URL du host `my.` non servie par le
  # portail (et hors /api/ et /rails/, exclus par la route) revient à la racine du
  # portail. Empêche les shells INTERNES de fuiter sur my.semisto.org.
  class RedirectsController < BaseController
    skip_before_action :require_member! # une redirection ne requiert pas d'auth

    def catch_all
      sub = params[:path].to_s
      # Un lien profond /my/… atterrissant sur le host dédié (helper préfixé
      # résiduel, lien copié depuis app.semisto.org, vieil email) est PRÉSERVÉ :
      # on retire le préfixe au lieu de renvoyer à l'accueil.
      if sub == "my" || sub.start_with?("my/")
        target = my_semisto_path(sub.delete_prefix("my"))
        target = "#{target}?#{request.query_string}" if request.query_string.present?
        return redirect_to target, status: :moved_permanently
      end

      redirect_to my_semisto_path("/"), status: :found
    end
  end
end

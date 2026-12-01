module Public
  # ISC-1387 (#1326) — LA CARTE PUBLIQUE D'UN PLAN.
  #
  # Servie sur `design.semisto.org/:slug` et, en secours tant que le DNS n'est
  # pas posé, sur `app.semisto.org/plans/:slug` — MÊME action, même rendu.
  #
  # ── CE QUI FAIT QU'ELLE NE FUIT PAS ───────────────────────────────────────
  #
  # `Public::BaseController` n'hérite PAS d'`ApplicationController` : ni
  # authentification, ni tenancy, ni `Current.hub`. Tout ce que la page rend se
  # calcule depuis la publication résolue par son slug — jamais depuis un
  # contexte de session. Il n'y a donc rien à « oublier de scoper » : le hub
  # n'existe pas dans cette pile.
  #
  # Et rien n'est écrit : toutes les actions sont des GET, la page est en
  # lecture seule de bout en bout.
  class PlansController < BaseController
    layout "public_plan"

    # Cinq minutes de cache HTTP public : une carte qu'on vient de publier
    # apparaît vite, et une carte qu'on partage largement ne réveille pas la
    # base à chaque visiteur.
    CACHE_SECONDS = 300

    def show
      publication, state = PlanPublication.resolve(params[:slug])

      case state
      when :missing then return head :not_found
      when :gone    then return render_gone(publication)
      when :moved   then return redirect_to(plan_path_for(publication.slug), status: :moved_permanently)
      end

      @publication = publication
      @scene = PublishedPlanScene.new(publication.design_version.snapshot)
      @concept = concept_of(publication)
      expires_in CACHE_SECONDS.seconds, public: true
    end

    # La fiche d'un plant, chargée PARESSEUSEMENT au clic sur un numéro.
    # Le numéro et la position viennent du snapshot (le plan est figé) ; la
    # fiche botanique vient du catalogue vivant (elle s'enrichit avec le temps,
    # et c'est voulu).
    def plant
      publication, state = PlanPublication.resolve(params[:slug])
      return head :not_found unless state == :ok || state == :moved

      @publication = publication
      scene = PublishedPlanScene.new(publication.design_version.snapshot)
      @markers = scene.markers_numbered(params[:number])
      return head :not_found if @markers.empty?

      @marker = @markers.first
      @species, @variety = PublishedPlanScene.botanical_record(@marker)
      expires_in CACHE_SECONDS.seconds, public: true
      # En frame, le fragment seul ; ouverte directement (sans JavaScript, ou
      # depuis la liste texte d'un lecteur d'écran), la fiche est une VRAIE
      # page. Un lien qui mène à un fragment nu est un lien cassé pour qui ne
      # passe pas par la carte.
      render layout: turbo_frame_request? ? false : "public_plan"
    end

    private

    # Le `Concept` de la scène — lu pour le FOND seulement (une image, que le
    # snapshot ne fige pas : décision D9). Aucun enfant vivant n'est touché.
    def concept_of(publication)
      parent = publication.recording&.parent
      parent&.recordable_type == "Concept" ? parent.recordable : nil
    end

    def render_gone(publication)
      @publication = publication
      render :gone, status: :gone
    end

    # L'adresse d'un plan sur L'HÔTE COURANT. Les deux hôtes n'ont pas le même
    # préfixe ; une redirection de slug doit rester sur celui d'où vient le
    # visiteur, sinon un test sur l'app le ferait sortir vers un DNS absent.
    def plan_path_for(slug) = design_host? ? "/#{slug}" : "/plans/#{slug}"

    def design_host? = request.host.to_s.start_with?("design.")
    helper_method :design_host?

    def public_plant_path_for(number)
      design_host? ? "/#{@publication.slug}/plants/#{number}" : "/plans/#{@publication.slug}/plants/#{number}"
    end
    helper_method :public_plant_path_for
  end
end

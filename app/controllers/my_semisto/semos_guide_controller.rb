module MySemisto
  # Le guide des Semos (epic #826, D32, ISC-1602) — dans My Semisto, réservé aux
  # membres (D33).
  #   index → le sommaire, et la recherche (`?q=`) dans tout le guide.
  #   show  → un chapitre, avec ce qui concerne le membre (sa prochaine fonte,
  #           ce qu'il peut encore dépenser, la charte qu'il a acceptée…).
  #
  # Tant que le hub n'a pas de règle Semos, il n'y a rien à expliquer : retour
  # à « Mes Semos », qui dit que les Semos ne sont pas encore ouverts.
  class SemosGuideController < BaseController
    before_action :require_asbl_member!
    before_action :load_guide

    def index
      return if redirige_vers_react

      @query = params[:q].to_s.strip.first(100)
      @results = @guide.search(@query) if @query.present?
    end

    def show
      return redirect_to(my_semisto_semos_guide_path) unless SemosGuide.chapter?(params[:chapitre])
      return if redirige_vers_react(chapitre: params[:chapitre])

      @chapter = @guide.chapter_for(params[:chapitre])
      @previous, @next = @guide.neighbours(@chapter.key).map { |key| key && @guide.chapter_for(key) }
      personal = SemosGuide::Personal.new(@guide, current_member)
      @wallet = personal.wallet
      @personal = personal.lines(@chapter.key)
    end

    private

    def load_guide
      hub = Semos::Wallet.hub_for(current_member)
      policy = hub && SemosPolicy.current_for(hub)
      return redirect_to(my_semisto_semos_path) unless policy
      @guide = SemosGuide.new(policy)
    end
  end
end

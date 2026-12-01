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
      @query = params[:q].to_s.strip.first(100)
      @results = @guide.search(@query) if @query.present?
    end

    def show
      return redirect_to(my_semisto_semos_guide_path) unless SemosGuide.chapter?(params[:chapitre])
      @chapter = @guide.chapter_for(params[:chapitre])
      @previous, @next = @guide.neighbours(@chapter.key).map { |key| key && @guide.chapter_for(key) }
      @wallet = SemosAccount.wallet_of(current_member)
      @personal = personal_lines(@chapter.key)
    end

    private

    # « Pour toi » : ce que le chapitre veut dire pour ce membre. Rien n'est
    # écrit à la main : tout se lit dans son portefeuille et la règle en vigueur.
    def personal_lines(key)
      return [ t("semos.guide.personal.ledger_size", count: @guide.ledger_size) ] if key == "ledger"
      return [] unless %w[earn spend demurrage overdraft charter].include?(key)
      return [] unless @wallet

      balance = @wallet.balance_cents
      case key
      when "earn"
        history_lines
      when "spend"
        caps_left_lines
      when "demurrage"
        amount = @guide.next_demurrage_cents(balance)
        [ amount.positive? ? t("semos.guide.personal.next_demurrage", amount: Semos.amount(amount)) : t("semos.guide.personal.no_demurrage") ]
      when "overdraft"
        spendable = balance - @wallet.floor_cents.to_i
        [ spendable.positive? ? t("semos.guide.personal.spendable", amount: Semos.amount(spendable)) : t("semos.guide.personal.at_floor") ]
      when "charter"
        acceptance = SemosCharterAcceptance.latest_for(current_member)
        acceptance ? [ t("semos.guide.personal.charter_accepted", version: acceptance.version, date: l(acceptance.accepted_at.to_date, format: "%-d %B %Y")) ] : []
      end
    end

    # « Il te reste 22 plants en Semos cette année » : un plafond commun par
    # pôle, un plafond propre par débouché.
    def caps_left_lines
      @guide.outlets.select(&:member_yearly_cap).uniq { |outlet| outlet.pole_wide_cap? ? [ :pole, outlet.pole_id ] : [ :outlet, outlet.id ] }.map do |outlet|
        left = [ outlet.member_yearly_cap - outlet.units_taken_by(current_member), 0 ].max
        if outlet.pole_wide_cap?
          t("semos.guide.personal.cap_left_pole", count: left, pole: outlet.pole.label)
        else
          t("semos.guide.personal.cap_left", count: left, title: outlet.title)
        end
      end
    end

    # « Tu as donné 312 h avant l'ouverture : 41 Semos reçus sur 312. »
    def history_lines
      plan = Semos::History.plan_for(@wallet)
      return [] unless plan
      [ t("semos.guide.personal.history", hours: Semos.amount(plan.hours_cents), granted: Semos.amount(plan.granted_cents),
          total: Semos.amount(plan.total_cents), monthly: Semos.amount(plan.monthly_cents)) ]
    end

    def load_guide
      hub = Semos::Wallet.hub_for(current_member)
      policy = hub && SemosPolicy.current_for(hub)
      return redirect_to(my_semisto_semos_path) unless policy
      @guide = SemosGuide.new(policy)
    end
  end
end

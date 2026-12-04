class SemosGuide
  # « Pour toi » : ce qu'un chapitre du guide veut dire pour CE membre (sa
  # prochaine fonte, ce qu'il peut encore dépenser, la charte qu'il a
  # acceptée…). Rien n'est écrit à la main : tout se lit dans son portefeuille
  # et la règle en vigueur. L'écran v1 (`MySemisto::SemosGuideController`) et
  # l'API v2 (`Api::V1::MySemosGuideController`) lisent les mêmes lignes ici.
  class Personal
    WALLET_CHAPTERS = %w[earn spend demurrage overdraft charter].freeze
    # Sans portefeuille, ces chapitres invitent à l'activer.
    INVITE_CHAPTERS = %w[demurrage overdraft charter].freeze

    attr_reader :guide, :member

    def initialize(guide, member)
      @guide = guide
      @member = member
    end

    def wallet
      return @wallet if defined?(@wallet)
      @wallet = SemosAccount.wallet_of(member)
    end

    def invite_to_activate?(key) = wallet.nil? && INVITE_CHAPTERS.include?(key.to_s)

    def lines(key)
      key = key.to_s
      return [ t("ledger_size", count: guide.ledger_size) ] if key == "ledger"
      return [] unless WALLET_CHAPTERS.include?(key) && wallet

      balance = wallet.balance_cents
      case key
      when "earn"
        history_lines
      when "spend"
        caps_left_lines
      when "demurrage"
        amount = guide.next_demurrage_cents(balance)
        [ amount.positive? ? t("next_demurrage", amount: Semos.amount(amount)) : t("no_demurrage") ]
      when "overdraft"
        spendable = balance - wallet.floor_cents.to_i
        [ spendable.positive? ? t("spendable", amount: Semos.amount(spendable)) : t("at_floor") ]
      when "charter"
        acceptance = SemosCharterAcceptance.latest_for(member)
        acceptance ? [ t("charter_accepted", version: acceptance.version, date: I18n.l(acceptance.accepted_at.to_date, format: "%-d %B %Y")) ] : []
      end
    end

    private

    # « Il te reste 22 plants en Semos cette année » : un plafond commun par
    # pôle, un plafond propre par débouché.
    def caps_left_lines
      guide.outlets.select(&:member_yearly_cap).uniq { |outlet| outlet.pole_wide_cap? ? [ :pole, outlet.pole_id ] : [ :outlet, outlet.id ] }.map do |outlet|
        left = [ outlet.member_yearly_cap - outlet.units_taken_by(member), 0 ].max
        if outlet.pole_wide_cap?
          t("cap_left_pole", count: left, pole: outlet.pole.label)
        else
          t("cap_left", count: left, title: outlet.title)
        end
      end
    end

    # « Tu as donné 312 h avant l'ouverture : 41 Semos reçus sur 312. »
    def history_lines
      plan = Semos::History.plan_for(wallet)
      return [] unless plan
      [ t("history", hours: Semos.amount(plan.hours_cents), granted: Semos.amount(plan.granted_cents),
          total: Semos.amount(plan.total_cents), monthly: Semos.amount(plan.monthly_cents)) ]
    end

    def t(key, **) = I18n.t("semos.guide.personal.#{key}", **)
  end
end

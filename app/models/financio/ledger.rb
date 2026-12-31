# ISC-1524 → ISC-1528 — « RECETTES ET DÉPENSES » : d'où vient l'argent, où il
# va, et comment la période se compare à la même période de l'année d'avant.
#
# HT, à la date des pièces, réalisé seulement (voir `Financio::Scope`). Une
# pièce sans catégorie n'est pas rangée d'office quelque part : elle apparaît
# « Non classé », avec son poids réel — c'est l'information.
module Financio
  class Ledger
    PERIODS = %w[ytd last_year rolling].freeze
    UNCLASSIFIED = :unclassified

    Line = Struct.new(:category, :cents, :previous_cents, keyword_init: true) do
      def unclassified? = category == UNCLASSIFIED
    end

    Person = Struct.new(:name, :user, :paid_cents, :billable_hours, :semos_hours, :expenses, keyword_init: true)

    attr_reader :scope, :period

    def initialize(scope, period: "ytd")
      @scope = scope
      @period = PERIODS.include?(period.to_s) ? period.to_s : "ytd"
    end

    def range
      today = scope.today
      case period
      when "last_year" then Date.new(today.year - 1, 1, 1)..Date.new(today.year - 1, 12, 31)
      when "rolling" then (today << 12) + 1..today
      else scope.year_to_date
      end
    end

    def previous_range = (range.first << 12)..(range.last << 12)

    def revenues_cents(r = range) = scope.revenues_in(r).sum(:amount_excl_vat_cents)
    def expenses_cents(r = range) = scope.expenses_in(r).sum(:amount_excl_vat_cents)
    def result_cents(r = range) = revenues_cents(r) - expenses_cents(r)

    def previous_revenues_cents = revenues_cents(previous_range)
    def previous_expenses_cents = expenses_cents(previous_range)
    def previous_result_cents = result_cents(previous_range)

    # ISC-1526 — par catégorie, avec la même période N−1.
    def revenue_lines = lines(:revenues_in)
    def expense_lines = lines(:expenses_in)

    # ISC-1525 — « pour 100 € » : les parts arrondies, qui retombent sur 100
    # (la plus grosse part absorbe l'écart d'arrondi).
    # Méthode du plus fort reste : chaque part est arrondie à l'unité inférieure,
    # puis les points manquants vont aux plus gros restes. La somme fait 100.
    def hundred(kind)
      source = (kind == :revenues ? revenue_lines : expense_lines).select { _1.cents.positive? }
      total = source.sum(&:cents)
      return [] unless total.positive?
      exact = source.map { |line| [ line, line.cents * 100.0 / total ] }
      missing = 100 - exact.sum { |_, share| share.floor }
      bumped = exact.sort_by { |_, share| -(share % 1) }.first(missing).map(&:first)
      exact.map { |line, share| [ line, share.floor + (bumped.include?(line) ? 1 : 0) ] }.reject { |_, share| share.zero? }
    end

    def expense_records = scope.expenses_in(range).includes(:poles, :supplier_contact, documents_attachments: :blob).recent
    def revenue_records = scope.revenues_in(range).includes(:pole, :contact, documents_attachments: :blob).recent

    # ISC-1528 — PRESTATIONS ET HEURES, CÔTE À CÔTE, PAR PERSONNE (transparence
    # totale décidée le 2026-09-23).
    #
    # Une dépense « appartient » à un membre quand son fournisseur est un
    # contact dont l'email est celui d'un utilisateur du hub — ou celui du
    # membre ASBL auquel le contact est lié. Pas de rapprochement par le NOM :
    # deux « Julie » dans un hub, et l'écran prêterait à l'une l'argent de
    # l'autre, devant tout le monde. Un fournisseur non rapproché reste listé
    # sous son nom de fournisseur, sans heures.
    def team
      @team ||= begin
        users_by_email = scope.hub.users.where(kind: "human").index_by { _1.email_address.to_s.downcase }
        paid = Hash.new(0)
        expenses = Hash.new { |h, k| h[k] = [] }
        names = {}
        scope.expenses_in(range).includes(supplier_contact: :member).find_each do |expense|
          user = user_for(expense.supplier_contact, users_by_email)
          next unless user || expense.supplier_contact
          key = user ? [ :user, user.id ] : [ :contact, expense.supplier_contact_id ]
          paid[key] += expense.amount_excl_vat_cents.to_i
          expenses[key] << expense
          names[key] = user ? user.full_name : expense.supplier_contact.display_name
        end
        hours = hours_by_user
        keys = paid.keys | hours.keys.map { [ :user, _1 ] }
        users = scope.hub.users.where(id: keys.select { _1.first == :user }.map(&:last)).index_by(&:id)
        keys.map do |key|
          user = key.first == :user ? users[key.last] : nil
          h = user ? hours[user.id] : nil
          Person.new(name: user&.full_name || names[key], user: user, paid_cents: paid[key],
                     billable_hours: h ? h[:billable] : nil, semos_hours: h ? h[:semos] : nil,
                     expenses: expenses[key].sort_by { -_1.amount_excl_vat_cents.to_i })
        end.select { _1.paid_cents.positive? || _1.billable_hours.to_f.positive? || _1.semos_hours.to_f.positive? }
           .sort_by { [ -_1.paid_cents, -(_1.billable_hours.to_f + _1.semos_hours.to_f) ] }
      end
    end

    # « D'où vient ce chiffre ? » — les pièces d'une catégorie sur la période,
    # les plus grosses d'abord (`kind` : :revenues ou :expenses).
    def records(kind, category)
      relationship = scope.public_send(kind == :revenues ? :revenues_in : :expenses_in, range)
      relationship = if category == UNCLASSIFIED
        relationship.where("TRIM(COALESCE(category, '')) = ''")
      else
        relationship.where("TRIM(category) = ?", category)
      end
      relationship.order(amount_excl_vat_cents: :desc)
    end

    private

    def lines(method)
      current = scope.public_send(method, range).group(:category).sum(:amount_excl_vat_cents)
      before = scope.public_send(method, previous_range).group(:category).sum(:amount_excl_vat_cents)
      merged = Hash.new { |h, k| h[k] = [ 0, 0 ] }
      current.each { |c, v| merged[normalize(c)][0] += v }
      before.each { |c, v| merged[normalize(c)][1] += v }
      merged.map { |c, (now, prev)| Line.new(category: c, cents: now, previous_cents: prev) }
            .select { _1.cents.positive? || _1.previous_cents.positive? }
            .sort_by { -_1.cents }
    end

    def normalize(category) = category.to_s.strip.presence || UNCLASSIFIED

    def user_for(contact, users_by_email)
      return nil unless contact
      [ contact.email, contact.member&.email ].compact.map { _1.to_s.downcase }.each do |email|
        user = users_by_email[email]
        return user if user
      end
      nil
    end

    # Heures déclarées dans les projets du hub, sur la période, par personne.
    def hours_by_user
      Scope.timesheets_for(scope.hub).where(worked_on: range)
           .group(:user_id, :billable).sum(:hours)
           .each_with_object(Hash.new { |h, k| h[k] = { billable: 0.0, semos: 0.0 } }) do |((user_id, billable), hours), acc|
             acc[user_id][billable ? :billable : :semos] += hours.to_f
           end
    end
  end
end

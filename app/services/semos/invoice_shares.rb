module Semos
  # LES SEMOS NÉS DES FACTURES (epic #826 phase 5, D1, D21, D25, P4, P5, ISC-1604).
  #
  #   Semos::InvoiceShares.run!(on: Date.current)   # la passe de la nuit, tous les hubs
  #   Semos::InvoiceShares.pending_for(wallet)      # la part client qui arrivera cette nuit
  #
  # Quand Semisto est payé en euros, deux canaux créent des Semos :
  #
  #   1. LA PART DES FACTURES (D1) : `invoice_fee_rate_bp` du montant HT de toute
  #      recette encaissée crée des Semos dans le POT COMMUN du hub — jamais sur
  #      le portefeuille du pôle qui facture (D21), jamais sur celui de la
  #      personne qui a travaillé (son temps passe par le pointage). Les ventes
  #      de la pépinière-école (pôle `nursery`, ou vente du comptoir) sont des
  #      fournitures : elles versent `supplies_fee_rate_bp` (P4 — 4 000 € de
  #      plants donnent 1 Semos à 1 %).
  #   2. LA PART CLIENT (D25) : `client_share_rate_bp` de ce qui est payé sur un
  #      projet de DESIGN est offert en Semos au client·e (porteur·euse du
  #      projet). Dès son premier paiement et sur chaque facture payée ensuite :
  #      un chantier de 6 000 € donne 7,5 Semos, qu'il soit payé en une fois ou
  #      en acompte + solde. Plusieurs porteurs se partagent la part. Sans
  #      portefeuille activé, la part attend : elle arrive la nuit qui suit
  #      l'activation.
  #
  # Un Semos vaut `reference_hourly_rate_cents` (40 € = 1 Semos) : 5 % de 6 000 €
  # HT = 300 € = 7,5 Semos.
  #
  # QUAND (P5) : à l'ENCAISSEMENT (statut « Encaissée »), pas à l'émission de la
  # facture — un Semos ne naît que d'un euro réellement entré. Seules comptent
  # les recettes encaissées depuis l'ouverture des Semos du hub, et la règle
  # appliquée est celle en vigueur le jour de l'encaissement : changer un taux
  # ne recalcule jamais le passé.
  #
  # LE REGISTRE SUIT LA COMPTA SANS LA RÉÉCRIRE (D7, D12), comme l'émission des
  # heures : une recette corrigée, repassée hors « Encaissée » ou supprimée, un
  # porteur retiré du projet — la nuit suivante contre-passe la part, visible,
  # et pose s'il y a lieu le bon montant. Une recette porte au plus UNE part au
  # pot vivante ; une ventilation de projet au plus UNE part vivante par
  # portefeuille. Un avoir (montant négatif) ne crée rien et ne retire rien : on
  # annule une facture en la supprimant ou en la sortant d'« Encaissée ».
  class InvoiceShares
    Result = Emission::Result

    # Un seul passage à la fois par hub (distinct de celui des heures).
    LOCK_KEY = 0x5E307

    class << self
      def run!(on: Date.current)
        SemosPolicy.distinct.pluck(:hub_id).sum(Result.empty) do |hub_id|
          new(Hub.find(hub_id), on: on).run!
        end
      end

      # La part client qui sera créditée la nuit prochaine (centi-Semos).
      def pending_for(wallet, on: Date.current)
        return 0 unless wallet&.active?
        new(wallet.hub, on: on).pending_for(wallet)
      end

      # Une part d'un montant en euros, en centi-Semos.
      def semos_cents(euro_cents, rate_bp, policy)
        return 0 unless euro_cents.to_i.positive?
        (euro_cents.to_d * rate_bp / (100 * policy.reference_hourly_rate_cents)).round.to_i
      end

      # Les ventes de la pépinière-école sont des fournitures (P4).
      def supplies?(revenue)
        revenue.shop_sale_id.present? || revenue.pole&.canonical_key == "nursery"
      end
    end

    attr_reader :hub, :on

    def initialize(hub, on: Date.current)
      @hub = hub
      @on = on
    end

    def run!
      return Result.empty unless opened_on

      SemosEntry.transaction do
        SemosEntry.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY}, #{hub.id.to_i})")
        reconcile_fees + reconcile_client_shares
      end
    end

    def pending_for(wallet)
      return 0 unless opened_on
      live = live_client_shares
      client_shares_due.select { |due| due[:wallet] == wallet }.sum do |due|
        grant = live[[ due[:allocation].id, wallet.id ]]
        grant ? due[:amount] - grant.amount_cents : due[:amount]
      end
    end

    private

    # ── 1. La part des factures, au pot commun ────────────────────────────────

    def reconcile_fees
      result = Result.empty
      due = fees_due
      live = live_fees

      live.each do |revenue_id, grant|
        amount = due[revenue_id]&.fetch(:amount)
        next if amount == grant.amount_cents
        result += safely do
          withdraw!(grant, "semos.invoices.fee_withdrawn")
          amount ? post_fee!(due[revenue_id], corrected: true) : Result.one(:withdrawn)
        end
      end

      due.each do |revenue_id, item|
        next if live.key?(revenue_id)
        result += safely { post_fee!(item) }
      end
      result
    end

    # { revenue_id => { revenue:, amount: } } — les recettes encaissées qui
    # doivent porter une part au pot (montant > 0).
    def fees_due
      @fees_due ||= received_revenues.each_with_object({}) do |revenue, index|
        policy = policy_on(paid_on(revenue))
        rate = self.class.supplies?(revenue) ? policy.supplies_fee_rate_bp : policy.invoice_fee_rate_bp
        amount = self.class.semos_cents(revenue.amount_excl_vat_cents, rate, policy)
        index[revenue.id] = { revenue: revenue, amount: amount } if amount.positive?
      end
    end

    def live_fees
      SemosEntry.where(kind: "invoice_fee", source_type: "Revenue", credit_account_id: pot.id)
                .where.missing(:reversal).includes(:source).index_by(&:source_id)
    end

    def post_fee!(item, corrected: false)
      revenue = item[:revenue]
      label = fee_label(revenue)
      Ledger.post!(debit: emission, credit: pot, amount_cents: item[:amount], kind: "invoice_fee",
                   occurred_on: on, source: revenue, source_label: label, memo: label)
      Result.one(corrected ? :corrected : :granted)
    end

    # ── 2. La part client, sur les projets de design ──────────────────────────

    def reconcile_client_shares
      result = Result.empty
      due = client_shares_due.index_by { |item| [ item[:allocation].id, item[:wallet].id ] }
      live = live_client_shares

      live.each do |key, grant|
        item = due[key]
        next if item && item[:amount] == grant.amount_cents
        result += safely do
          withdraw!(grant, "semos.invoices.client_share_withdrawn")
          item ? post_client_share!(item, corrected: true) : Result.one(:withdrawn)
        end
      end

      due.each do |key, item|
        next if live.key?(key) || !item[:wallet].active?
        result += safely { post_client_share!(item) }
      end
      result
    end

    # [{ allocation:, wallet:, amount: }] — pour chaque ventilation d'une recette
    # encaissée sur un projet de design, la part de chaque porteur qui a un
    # portefeuille ouvert dans ce hub.
    def client_shares_due
      @client_shares_due ||= begin
        revenues = received_revenues.index_by(&:id)
        allocations = RevenueAllocation.where(revenue_id: revenues.keys)
                                       .joins(:project).where(projects: { kind: "design", hub_id: hub.id })
                                       .includes(:project).order(:id)
        holders = holders_by_project(allocations.map(&:project_id).uniq)

        allocations.flat_map do |allocation|
          revenue = revenues.fetch(allocation.revenue_id)
          contacts = holders.fetch(allocation.project_id, [])
          next [] if contacts.empty?
          policy = policy_on(paid_on(revenue))
          share = self.class.semos_cents(allocation.amount_cents, policy.client_share_rate_bp, policy) / contacts.size
          next [] unless share.positive?

          contacts.filter_map do |contact|
            wallet = wallet_for(contact)
            { allocation: allocation, revenue: revenue, wallet: wallet, amount: share } if wallet
          end
        end
      end
    end

    # Les porteurs d'un projet qu'on peut joindre (même règle que l'adhésion
    # offerte, DesignClientMembership) : un contact avec une adresse.
    def holders_by_project(project_ids)
      ProjectHolder.where(project_id: project_ids).includes(:contact).order(:position, :id)
                   .group_by(&:project_id)
                   .transform_values { |rows| rows.map(&:contact).compact.select { |c| c.email.present? || c.member_id } }
    end

    def wallet_for(contact)
      member_id = contact.member_id || Member.find_by_any_email(contact.email)&.id
      member_id && wallets[member_id]
    end

    # Les portefeuilles ouverts du hub, indexés par membre.
    def wallets
      @wallets ||= SemosAccount.wallets.open.where(hub: hub).index_by(&:member_id)
    end

    def live_client_shares
      @live_client_shares ||= SemosEntry.where(kind: "client_share", source_type: "RevenueAllocation",
                                               credit_account_id: wallets.values.map(&:id))
                                        .where.missing(:reversal).includes(:credit_account)
                                        .index_by { |entry| [ entry.source_id, entry.credit_account_id ] }
    end

    def post_client_share!(item, corrected: false)
      label = client_share_label(item[:allocation], item[:revenue])
      Ledger.post!(debit: emission, credit: item[:wallet], amount_cents: item[:amount], kind: "client_share",
                   occurred_on: on, source: item[:allocation], source_label: label, memo: label)
      Result.one(corrected ? :corrected : :granted)
    end

    # ── Commun ────────────────────────────────────────────────────────────────

    # Les recettes du hub encaissées entre l'ouverture des Semos et aujourd'hui.
    def received_revenues
      @received_revenues ||= Revenue.where(hub_id: hub.id, status: "received")
                                    .where("COALESCE(revenues.received_at, revenues.date) BETWEEN ? AND ?", opened_on, on)
                                    .includes(:pole).order(:id).to_a
    end

    def paid_on(revenue) = revenue.received_at || revenue.date

    def policy_on(date)
      @policies ||= {}
      @policies[date] ||= SemosPolicy.in_force_on(hub, date)
    end

    def opened_on
      @opened_on ||= hub.semos_policies.minimum(:effective_from)&.then { |date| date <= on ? date : nil }
    end

    def emission = @emission ||= SemosAccount.system!(hub, :emission)
    def pot = @pot ||= SemosAccount.system!(hub, :community_pot)

    def withdraw!(grant, key)
      Ledger.reverse!(grant, occurred_on: on, memo: I18n.t(key, label: grant.source_label))
    end

    # « Facture « Jardin de l'école » · 6 000 € HT encaissés le 14 octobre » :
    # copié dans l'écriture, il survit à la suppression de la recette.
    def fee_label(revenue)
      I18n.t("semos.invoices.fee_label", name: revenue.name, amount: euros(revenue.amount_excl_vat_cents),
             date: Semos.date(paid_on(revenue), year: false))
    end

    def client_share_label(allocation, revenue)
      I18n.t("semos.invoices.client_share_label", project: allocation.project.name,
             amount: euros(allocation.amount_cents), date: Semos.date(paid_on(revenue), year: false))
    end

    def euros(cents)
      ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", format: "%n %u", separator: ",",
                                                     delimiter: " ", strip_insignificant_zeros: true)
    end

    def safely
      SemosEntry.transaction(requires_new: true) { yield }
    rescue Ledger::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.warn("[semos:factures] hub #{hub.id} : #{e.class} — #{e.message}")
      Result.one(:failed)
    end
  end
end

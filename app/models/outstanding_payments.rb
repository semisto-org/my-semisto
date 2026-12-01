# 2026-11-01 — L'ARGENT EN SUSPENS, pour l'accueil d'Administratif : ce qu'on
# doit payer (dépenses « en traitement » ou « à payer ») et ce qu'on attend
# (recettes « à encaisser »). Michael : « en arrivant, je dois voir en un coup
# d'œil les paiements à faire et les recettes en attente de paiement ».
#
# Volontairement SANS borne d'exercice : une facture de l'an passé encore
# impayée reste à payer, c'est même la plus pressante. La structure choisie,
# elle, s'applique (un chiffre d'Yggdrasil sur l'accueil de Semisto serait faux).
#
# L'échéance : la date d'échéance de la facture émise quand la recette en a une,
# sinon la date de la pièce + 30 jours (le délai belge par défaut, le même que
# `SalesInvoice::PAYMENT_DAYS`). Une pièce sans date prend sa date de saisie.
# Lecture pure.
class OutstandingPayments
  DEFAULT_TERM_DAYS = SalesInvoice::PAYMENT_DAYS
  LIMIT = 6
  PAYABLE_STATUSES = %w[ready_for_payment processing].freeze

  Item = Data.define(:kind, :id, :label, :party, :status, :due_on, :amount_cents) do
    def overdue?(today = Date.current) = due_on < today
    def days_late(today = Date.current) = (today - due_on).to_i
  end

  Summary = Data.define(:items, :count, :total_cents, :overdue_count, :overdue_cents, :status_counts) do
    def shown = items.first(LIMIT)
    def more = count - shown.size
    def empty? = count.zero?
  end

  attr_reader :hub, :structure, :today

  def initialize(hub:, structure: nil, today: Date.current)
    @hub, @structure, @today = hub, structure, today
  end

  # Dépenses à payer : « à payer » d'abord dans le geste, mais l'ordre
  # d'affichage est celui de l'urgence (retard le plus ancien en tête).
  def payables
    @payables ||= summarize(
      scoped(hub.expenses).where(status: PAYABLE_STATUSES).includes(:supplier_contact).map do |ex|
        base = ex.invoice_date || ex.created_at.to_date
        Item.new(:expense, ex.id, ex.name.presence, ex.supplier.presence || ex.supplier_contact&.display_name,
                 ex.status, base + DEFAULT_TERM_DAYS, ex.total_incl_vat_cents.to_i)
      end
    )
  end

  # Recettes en attente de paiement : confirmées, pas encore encaissées.
  def receivables
    @receivables ||= begin
      revenues = scoped(hub.revenues).where(status: "confirmed").includes(:contact).to_a
      due_dates = SalesInvoice.where(revenue_id: revenues.map(&:id), status: "issued")
                              .where.not(due_date: nil).group(:revenue_id).minimum(:due_date)
      summarize(
        revenues.map do |rev|
          due = due_dates[rev.id] || (rev.date || rev.created_at.to_date) + DEFAULT_TERM_DAYS
          Item.new(:revenue, rev.id, rev.name.presence, rev.contact&.display_name,
                   rev.status, due, rev.total_incl_vat_cents.to_i)
        end
      )
    end
  end

  private

  def scoped(scope) = structure ? scope.where(structure_id: structure.id) : scope

  def summarize(items)
    sorted = items.sort_by { |i| [ i.due_on, -i.amount_cents ] }
    overdue = sorted.select { |i| i.overdue?(today) }
    Summary.new(items: sorted, count: sorted.size, total_cents: sorted.sum(&:amount_cents),
                overdue_count: overdue.size, overdue_cents: overdue.sum(&:amount_cents),
                status_counts: sorted.map(&:status).tally)
  end
end

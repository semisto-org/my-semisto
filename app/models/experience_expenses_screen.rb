# v2 : les frais du formateur pour une session Semisto Experience, ce que rend
# `MySemisto::ExperienceController#expenses` (`experience/expenses`) : ses frais
# encodés (un frais se retire tant que la comptabilité ne l'a pas traité), les
# frais prévus de sa proposition, et le formulaire pour en encoder un avec son
# justificatif, rattaché à un frais prévu ou « non prévu ».
class ExperienceExpensesScreen
  H = ApplicationController.helpers

  def initialize(proposal)
    @proposal = proposal
    @activity = proposal.project
  end

  def self.expenses_of(proposal) = Expense.where(experience_trainer_id: proposal.experience_trainer_id, project_id: proposal.project_id)

  # Un frais se retire tant qu'il est en traitement et qu'aucun mouvement ne l'a rapproché.
  def self.removable?(expense) = expense.status == "processing" && expense.reconciled_transactions.none?

  def as_json(*)
    expenses = self.class.expenses_of(@proposal).includes(:reconciled_transactions).order(:created_at, :id).to_a
    planned = @proposal.planned_costs
    {
      activity_id: @activity.id,
      title: t("title"),
      subtitle: @activity.name,
      back: { label: I18n.t("my_semisto.experience.messages.back"), href: "/app/member/experience/#{@activity.id}" },
      mine_title: t("mine"),
      total: t("total", amount: eur(expenses.sum { _1.total_incl_vat_cents.to_i })),
      none: t("none"),
      items: expenses.map do |e|
        {
          id: e.id, name: e.name.to_s,
          unplanned: e.experience_unplanned? ? t("unplanned") : nil,
          meta: [ e.supplier.presence, (I18n.l(e.invoice_date, format: :long) if e.invoice_date), t("statuses.#{e.status}", default: e.status) ].compact.join(" · "),
          amount: eur(e.total_incl_vat_cents),
          can_destroy: self.class.removable?(e)
        }
      end,
      destroy_label: t("destroy"),
      destroy_confirm: t("destroy_confirm"),
      planned_title: t("planned"),
      planned: planned.map { |c| "#{c['label']} · #{eur(c['amount_cents'])}" },
      cap_hint: t("cap_hint"),
      form: {
        title: t("new"),
        planned_label: t("planned_cost"), choose: t("choose"),
        options: planned.each_with_index.map { |c, i| { value: i.to_s, label: "#{c['label']} (#{eur(c['amount_cents'])})" } } +
                 [ { value: "unplanned", label: t("unplanned_option") } ],
        name_label: t("name"), name_placeholder: t("name_placeholder"),
        supplier_label: t("supplier"),
        date_label: t("date"), date_default: @proposal.experience_slot.date.iso8601,
        amount_label: t("amount"),
        document_label: t("document"),
        unplanned_hint: t("unplanned_hint"),
        submit_label: t("submit")
      }
    }
  end

  private

  def t(key, **) = I18n.t("my_semisto.experience.expenses.#{key}", **)
  def eur(cents) = H.eur_cents(cents)
end

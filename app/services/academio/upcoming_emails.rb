module Academio
  # « PARTIRA TOUT SEUL » (refonte, étape 6 — 2026-10-16). Les e-mails
  # automatiques d'une session existent depuis longtemps — rappel J-7, relance
  # de solde, demande de retour, relance d'acompte — mais on ne les voyait nulle
  # part avant qu'ils partent (design « Périmètre de Terranova », écran 2). Ce
  # bandeau dit, pour chaque sorte, la PROCHAINE date d'envoi.
  #
  # Les dates se lisent dans la règle du job (`AcademyLifecycleEmailsJob`), jamais
  # dans une copie : `reminder_date_for`, `feedback_date_for`, `DEPOSIT_REMINDERS`
  # et `type_allows?` sont les mêmes que ceux qui décident de l'envoi.
  #
  # C'est une ANNONCE, pas une promesse : le job revérifie tout le jour venu (un
  # solde réglé entre-temps ne sera pas relancé). D'où les deux règles qui
  # gardent l'annonce honnête : une relance de solde ne s'annonce que si quelqu'un
  # doit encore de l'argent, une relance d'acompte que si quelqu'un attend le sien.
  class UpcomingEmails
    Item = Data.define(:kind, :date)

    def self.for(activity, sessions:, participants:, today: Date.current)
      new(activity, sessions, participants, today).items
    end

    def initialize(activity, sessions, participants, today)
      @activity = activity
      @type = activity.training_type
      @sessions = sessions
      @participants = participants.reject { |pa| pa.status == "cancelled" }
      @today = today
    end

    # Une ligne par sorte d'e-mail, la plus proche d'abord.
    def items
      return [] unless @activity.academy? && !@activity.academy_cancelled?

      found = {}
      found["reminder"] = next_date { |own| AcademyLifecycleEmailsJob.reminder_date_for(own) } if allows?("reminder") && @participants.any?
      found["balance"] = next_date { |own| AcademyLifecycleEmailsJob.reminder_date_for(own) } if allows?("balance") && balance_due?
      found["feedback"] = next_date { |own| AcademyLifecycleEmailsJob.feedback_date_for(own) } if allows?("feedback") && @participants.any?
      found["deposit_reminder"] = next_deposit_reminder if allows?("deposit_reminder")
      found["installments"] = next_installment_reminder if allows?("installments")
      found.compact.map { |kind, date| Item.new(kind:, date:) }.sort_by(&:date)
    end

    private

    def allows?(kind) = AcademyLifecycleEmailsJob.type_allows?(@type, kind)

    def next_date
      @sessions.filter_map { |own| yield(own) }.select { |d| d >= @today }.min
    end

    # Une inscription à échéancier n'a pas de relance de solde ni d'acompte : ses
    # échéances ont leurs propres rappels (même règle que le job).
    def balance_due? = @participants.any? { |pa| pa.payment_plan.nil? && pa.payments.any? { |pmt| pmt.status == "pending" } }

    # Échéancier : le prochain rappel d'une échéance non réglée (J-7, J+3, puis chaque semaine).
    def next_installment_reminder
      @participants.filter_map(&:payment_plan).flat_map do |plan|
        plan.payment_installments.reject(&:paid?).flat_map { |i| AcademyLifecycleEmailsJob.installment_reminder_dates(i, @today) }
      end.select { |d| d >= @today }.min
    end

    # J+7 puis J+21 après la création d'un paiement resté en attente, pour une
    # inscription qui n'a pas encore versé son acompte.
    def next_deposit_reminder
      @participants.select { |pa| pa.awaiting_deposit? && pa.payment_plan.nil? }.flat_map do |pa|
        pa.payments.select { |pmt| pmt.status == "pending" }.flat_map do |pmt|
          AcademyLifecycleEmailsJob::DEPOSIT_REMINDERS.keys.map { |days| pmt.created_at.to_date + days }
        end
      end.select { |d| d >= @today }.min
    end
  end
end

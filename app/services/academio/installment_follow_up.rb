# Academy (Weekly Academy 2026-12-16) : LE SUIVI D'UNE ÉCHÉANCE EN RETARD.
#
# Une échéance non réglée est relancée 3 jours après sa date, puis CHAQUE
# SEMAINE tant que l'argent manque (Michael, 2026-12-16 : sans garde bancaire ;
# l'e-mail dit qu'un virement fait ces derniers jours a pu se croiser avec lui).
# La règle vit ici : le job décide avec elle, les écrans l'affichent.
module Academio
  class InstallmentFollowUp
    LAG_DAYS = PaymentInstallment::OVERDUE_LAG_DAYS
    WEEKLY_DAYS = 7
    KINDS = %w[installment_overdue installment_weekly].freeze

    attr_reader :installment, :today

    def initialize(installment, today: Date.current, deliveries: nil)
      @installment = installment
      @today = today
      @deliveries = deliveries
    end

    # Les relances « en retard » déjà parties pour cette échéance (J+3 puis
    # hebdomadaires), les plus anciennes d'abord.
    def deliveries
      @deliveries ||= installment.academy_email_deliveries.select { |d| !d.manual && KINDS.include?(d.kind) }.sort_by(&:sent_at)
    end

    def reminders_count = deliveries.size
    def last_reminded_on = deliveries.last&.sent_at&.in_time_zone&.to_date
    def overdue? = installment.overdue?(today)
    def days_late = overdue? ? (today - installment.due_on).to_i : 0

    # Le jour de la prochaine relance : J+3, puis une semaine après la dernière.
    # Une échéance posée déjà en retard (échéancier saisi après coup) attend
    # une semaine : la personne vient de recevoir son échéancier.
    def next_on
      return nil if installment.paid? || installment.due_on.blank?
      return last_reminded_on + WEEKLY_DAYS if last_reminded_on

      first = installment.due_on + LAG_DAYS
      created = installment.created_at&.in_time_zone&.to_date
      created && created > installment.due_on ? [ first, created + WEEKLY_DAYS ].max : first
    end

    def due_today?
      nxt = next_on
      overdue? && nxt.present? && nxt <= today
    end

    def next_kind = reminders_count.zero? ? "installment_overdue" : "installment_weekly"

    # Où en est le retard d'un échéancier, pour les écrans (ligne d'inscription,
    # accueil Academy) : nil sans échéance en retard. Les relances comptées et
    # la prochaine sont celles de l'échéance la plus ancienne en retard ; le
    # montant additionne toutes les échéances en retard.
    def self.summary(plan, today: Date.current)
      return nil unless plan

      late = plan.payment_installments.select { |i| i.overdue?(today) }
      return nil if late.empty?

      oldest = late.min_by(&:due_on)
      follow = new(oldest, today: today)
      participant = plan.participant
      activity = participant.recording&.bucket
      stopped = participant.contact&.email.blank? || participant.status == "cancelled" ||
                !AcademyLifecycleEmailsJob.type_allows?(activity&.training_type, "installments")
      {
        en_retard_cents: late.sum(&:remaining_cents),
        echeances: late.size,
        depuis: oldest.due_on.iso8601,
        jours: follow.days_late,
        relances: follow.reminders_count,
        derniere_relance: follow.last_reminded_on&.iso8601,
        prochaine_relance: stopped ? nil : [ follow.next_on, today ].compact.max&.iso8601,
        relance_coupee: stopped
      }
    end
  end
end

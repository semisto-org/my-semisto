# Academio (emails automatiques) — job quotidien du cycle de vie d'inscription :
#   • J+7 puis J+21 après l'inscription : relance de l'acompte laissé en attente
#   • J-7 avant une séance : rappel (logistique) + relance du solde si un paiement reste
#   • lendemain d'une séance terminée : demande de retour
#   • échéancier : J-7 avant chaque échéance, puis J+3 et chaque semaine tant qu'elle n'est pas réglée
# Chaque email respecte le réglage du TYPE d'activité et n'est envoyé qu'une fois
# (journal AcademyEmailDelivery). Idempotent — rejouable sans doublon.
class AcademyLifecycleEmailsJob < ApplicationJob
  queue_as :default

  # #1077 — LES DEUX ÉCHÉANCES DE LA RELANCE D'ACOMPTE, et leur clé de journal.
  #
  # La fenêtre est un JOUR EXACT, pas « au moins 7 jours ». Deux raisons, et la
  # seconde est la plus importante : un seuil « ≥ 7 j » ferait partir, au premier
  # passage du job en production, une relance à TOUTE inscription impayée depuis des
  # mois — une salve d'e-mails vers des gens dont l'affaire est réglée depuis
  # longtemps autrement. Un jour exact ne réveille que les inscriptions dont c'est
  # aujourd'hui l'anniversaire, et le journal fait le reste.
  DEPOSIT_REMINDERS = { 7 => "deposit_reminder_d7", 21 => "deposit_reminder_d21" }.freeze

  # En deçà de ce délai avant la prochaine séance, la relance de SOLDE (J-7) prend le
  # relais : deux messages qui réclament le même argent la même semaine, ce serait du
  # harcèlement, et le second dirait mieux les choses.
  DEPOSIT_REMINDER_FLOOR = 7

  # #1018 — LA RÈGLE DES DATES VIT ICI, ET NULLE PART AILLEURS. La sous-page
  # « Emails » annonce ce qui va partir ; elle doit lire la règle du job, pas en
  # recopier une seconde qui divergerait au premier réglage.
  REMINDER_LEAD_DAYS = 7
  FEEDBACK_LAG_DAYS = 1

  # Le jour où le rappel (et la relance de solde) partiront pour cette séance.
  # nil si la séance n'a pas de début — il n'y a alors rien à annoncer.
  def self.reminder_date_for(session)
    session&.starts_at&.in_time_zone&.to_date&.-(REMINDER_LEAD_DAYS)
  end

  # Le réglage du TYPE d'activité gouverne chaque email — sans type, tout est
  # activé (opt-out). Public : la sous-page « Emails » annonce l'état des
  # réglages, et doit lire la même règle que celle qui décide de l'envoi.
  def self.type_allows?(type, kind) = type.nil? || type.email_enabled?(kind)

  # Le jour où la demande de retour partira : le LENDEMAIN de la fin de séance
  # (une séance sans fin déclarée se termine quand elle commence).
  def self.feedback_date_for(session)
    (session&.ends_at || session&.starts_at)&.in_time_zone&.to_date&.+(FEEDBACK_LAG_DAYS)
  end

  # Échéancier : les jours où partent les rappels d'une échéance : J-7, puis la
  # prochaine relance de retard (J+3, puis chaque semaine), lue dans
  # `Academio::InstallmentFollowUp`. La sous-page « Emails » les annonce.
  def self.installment_reminder_dates(installment, today = Date.current)
    return [] if installment.due_on.blank?

    [ installment.due_on - PaymentInstallment::UPCOMING_LEAD_DAYS,
      Academio::InstallmentFollowUp.new(installment, today: today).next_on ].compact
  end

  def perform(on: Date.current)
    deposit_reminders(on)
    # 2026-12-16 — paiement en plusieurs fois : prélèvement des mensualités du
    # jour, nouvel essai 3 jours après un échec, alerte à la coordination à J+14.
    Academio::InstallmentDebits.run(on: on)
    installment_reminders(on)

    # ── J-7 : rappel de séance + relance du solde ──────────────────────────
    sessions_starting_on(on + REMINDER_LEAD_DAYS).each do |rec|
      session, activity = rec.recordable, rec.bucket
      next unless activity&.academy?
      type = activity.training_type
      # 2026-10-28 — un workflow lancé qui écrit aux participant·es avant la
      # formation porte déjà les infos pratiques : le rappel se tait.
      remind = type_allows?(type, "reminder") && !Academio::LifecycleEmails.reminder_replaced?(activity)
      participants_of(activity).each do |participant|
        deliver(participant, "reminder", session) { AcademyMailer.session_reminder(participant, session) } if remind
        # Une inscription à échéancier a ses propres rappels, échéance par
        # échéance : la relance de solde réclamerait d'un coup ce qui est étalé.
        if type_allows?(type, "balance") && participant.payment_plan.nil? &&
           participant.payments.any? { |pmt| pmt.status == "pending" }
          deliver(participant, "balance", session) { AcademyMailer.balance_reminder(participant, session) }
        end
      end
    end

    # ── Lendemain d'une séance : demande de retour ─────────────────────────
    sessions_ended_on(on - FEEDBACK_LAG_DAYS).each do |rec|
      session, activity = rec.recordable, rec.bucket
      next unless activity&.academy?
      type = activity.training_type
      next unless type_allows?(type, "feedback")
      participants_of(activity).each do |participant|
        deliver(participant, "feedback", session) { AcademyMailer.feedback_request(participant, session) }
      end
    end
  end

  private

  # ── J+7 / J+21 : l'acompte qui n'est jamais arrivé ─────────────────────────
  def deposit_reminders(on)
    DEPOSIT_REMINDERS.each do |days, key|
      pending_payments_created_on(on - days).each do |payment|
        participant = payment.participant
        next unless deposit_reminder_due?(participant, payment, on)
        next unless AcademyEmailDelivery.record_once!(participant: participant, kind: key)

        AcademyMailer.deposit_reminder(payment).deliver_later
      end
    end
  end

  # Les paiements EN ATTENTE nés ce jour-là, sur une inscription vivante d'une
  # activité de formation vivante. Le filtre de spine est le même que partout :
  # recording actif, activité non annulée.
  def pending_payments_created_on(date)
    Payment.where(status: "pending")
           .where("DATE(payments.created_at) = ?", date)
           .joins(participant: :recording)
           .merge(Recording.active.not_in_cancelled_activity)
           .preload(participant: [ :contact, :payments, :participant_category,
                                   :registration_packs, { recording: :bucket } ])
           .to_a
  end

  # Les cinq raisons de se taire. Chacune vient d'un cas réel du contrat #1077.
  def deposit_reminder_due?(participant, payment, on)
    return false if participant.nil? || participant.status == "cancelled"

    activity = participant.recording&.bucket
    return false unless activity&.academy?
    return false unless type_allows?(activity.training_type, "deposit_reminder")
    # Un échéancier est posé : ses propres rappels prennent le relais.
    return false if participant.payment_plan.present?
    # Rien à réclamer : le duo payé par l'inscrit·e principal·e (#1076), ou un solde
    # déjà couvert par un autre paiement encaissé. Le paiement en attente peut très
    # bien traîner sans que personne ne doive quoi que ce soit.
    return false unless participant.awaiting_deposit?
    return false unless payment.payable?

    # La séance approche : la relance de solde J-7 dit mieux les choses.
    next_session = next_session_date(activity)
    return false if next_session && next_session < on + DEPOSIT_REMINDER_FLOOR

    true
  end

  # ── Échéancier : J-7 avant l'échéance, puis J+3 et chaque semaine ─────────
  #
  # Le rappel J-7 suit la règle du JOUR EXACT (un échéancier posé avec des
  # échéances déjà passées ne déclenche pas de salve de rappels « à venir »).
  # La relance d'une échéance EN RETARD part à J+3 puis toutes les semaines tant
  # que l'argent manque (Weekly Academy 2026-12-16) : la règle des dates vit
  # dans `Academio::InstallmentFollowUp`.
  def installment_reminders(on)
    installments_due_on(on + PaymentInstallment::UPCOMING_LEAD_DAYS).each do |installment|
      participant = installment.payment_plan.participant
      next unless installment_reminder_due?(participant, installment)
      next unless AcademyEmailDelivery.record_once!(participant: participant, kind: "installment_upcoming", payment_installment: installment)

      installment.ensure_pending_payment!
      # Prélèvement automatique : le J-7 annonce le prélèvement, rien à faire.
      stage = installment.payment_plan.auto_debit? ? "debit_upcoming" : "upcoming"
      AcademyMailer.installment_reminder(installment, stage).deliver_later
    end

    overdue_installments(on).each do |installment|
      participant = installment.payment_plan.participant
      next unless installment_reminder_due?(participant, installment)

      follow_up = Academio::InstallmentFollowUp.new(installment, today: on)
      next unless follow_up.due_today?
      # Prélèvement automatique : le J+3 est le second essai de prélèvement, dont
      # l'échec écrit lui-même (`InstallmentDebits.failed!`, genre
      # installment_overdue) ; rien ne part pendant un prélèvement en cours.
      if installment.payment_plan.auto_debit?
        next if follow_up.next_kind == "installment_overdue" || installment.debit_status == "processing"
      end
      next unless AcademyEmailDelivery.record_follow_up!(participant: participant, installment: installment,
                                                         kind: follow_up.next_kind, on: on,
                                                         within: Academio::InstallmentFollowUp::WEEKLY_DAYS)

      installment.ensure_pending_payment!
      stage = follow_up.next_kind == "installment_overdue" ? "overdue" : "weekly"
      AcademyMailer.installment_reminder(installment, stage).deliver_later
    end
  end

  def installments_due_on(date) = installments_scope.where(due_on: date).to_a

  def overdue_installments(on)
    installments_scope.where(due_on: ...(on - Academio::InstallmentFollowUp::LAG_DAYS + 1))
                      .preload(:academy_email_deliveries).to_a
  end

  def installments_scope
    PaymentInstallment.joins(payment_plan: { participant: :recording })
                      .merge(Recording.active.not_in_cancelled_activity)
                      .preload(:payment, payment_plan: [ { payment_installments: :payment }, { participant: [ :contact, :payments, { recording: :bucket } ] } ])
  end

  def installment_reminder_due?(participant, installment)
    return false if participant.status == "cancelled" || participant.contact&.email.blank?
    return false if installment.paid?

    activity = participant.recording&.bucket
    activity&.academy? && type_allows?(activity.training_type, "installments")
  end

  def next_session_date(activity)
    Recording.active.without_cancelled_events # ISC-1042 (#1161)
             .where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .where("se.starts_at IS NOT NULL")
             .minimum(Arel.sql("DATE(se.starts_at)"))
  end

  def type_allows?(type, kind) = self.class.type_allows?(type, kind)

  # Envoie une seule fois (réserve dans le journal avant d'enfiler).
  def deliver(participant, kind, session)
    return unless AcademyEmailDelivery.record_once!(participant: participant, kind: kind, schedule_entry: session)
    yield.deliver_later
  end

  def sessions_starting_on(date)
    Recording.active.not_in_cancelled_activity # #995
             .without_cancelled_events # ISC-1042 (#1161) — aucun J-x pour une séance annulée
             .where(recordable_type: "ScheduleEntry")
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .where("DATE(se.starts_at) = ?", date)
             .preload(:recordable, :bucket)
  end

  def sessions_ended_on(date)
    Recording.active.not_in_cancelled_activity # #995
             .without_cancelled_events # ISC-1042 (#1161)
             .where(recordable_type: "ScheduleEntry")
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .where("DATE(COALESCE(se.ends_at, se.starts_at)) = ?", date)
             .preload(:recordable, :bucket)
  end

  def participants_of(activity)
    Recording.active.where(recordable_type: "Participant", bucket_id: activity.id)
             .preload(recordable: %i[contact payments payment_plan])
             .map(&:recordable).reject { |p| p.status == "cancelled" }
  end
end

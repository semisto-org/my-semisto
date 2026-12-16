# Academio (emails automatiques) — journal d'envoi : un email du cycle de vie n'est
# envoyé qu'UNE fois (par participant, type d'email, et séance le cas échéant).
# `record_once!` réserve l'envoi de façon idempotente et renvoie true si c'est le premier.
#
# #1018 (ISC-856/857) — LE JOURNAL A DEUX POPULATIONS, ET IL FAUT LES SÉPARER.
#
#   • les envois AUTOMATIQUES (`manual: false`) — confirmation à l'inscription
#     publique, rappel J-7, relance de solde, demande de retour. Ils sont
#     idempotents par construction : une ligne = « c'est parti, on ne le refait
#     jamais ».
#   • les envois MANUELS (`manual: true`) — le lien de paiement envoyé depuis
#     l'inscription, le renvoi d'une confirmation. Ils se RÉPÈTENT : chaque
#     geste écrit sa propre ligne, et le journal montre les deux envois.
#
# La séparation est portée par la colonne `manual`, et `record_once!` ne compte
# QUE les lignes automatiques. Sans ça, renvoyer une confirmation à la main
# poserait une ligne `confirmation` qui ferait taire l'envoi automatique — un
# geste de dépannage qui casse le cycle de vie de la personne suivante.
class AcademyEmailDelivery < ApplicationRecord
  # ISC-1072 (#1170) — envoyer un e-mail au nom d'un projet EST une écriture sur
  # ce projet. Les envois AUTOMATIQUES (jobs, inscription publique) n'ont pas
  # d'acteur — `Current.user` y est nul — et la garde se tait pour eux ; ce sont
  # les envois MANUELS, faits depuis un écran, qu'elle borne.
  include ProjectWriteGuarded

  # #1077 — la relance d'acompte porte UNE CLÉ PAR ÉCHÉANCE : sans ça, le journal ne
  # saurait pas distinguer « J+7 déjà envoyé » de « J+21 déjà envoyé », et la seconde
  # relance ne partirait jamais. `deposit_reminder` (sans suffixe) est le geste MANUEL,
  # dont l'idempotence est journalière et non définitive — on doit pouvoir relancer
  # quelqu'un une seconde fois la semaine suivante.
  # `payment_link` rejoint les emails du cycle de vie : il est le seul à
  # n'exister QU'en manuel (aucun job ne l'envoie), mais il part bien à la même
  # personne depuis le même écran — le journal doit le montrer.
  # L'ordre est celui qu'une inscription rencontre dans le temps — il sert de
  # colonnes à la matrice « qui a reçu quoi ».
  # Échéancier (2026-10-20) — `payment_plan` est l'échéancier envoyé à la main ;
  # les deux rappels d'échéance sont journalisés PAR ÉCHÉANCE
  # (`payment_installment`), sinon le rappel de décembre ferait taire celui de
  # février.
  KINDS = %w[confirmation deposit_reminder deposit_reminder_d7 deposit_reminder_d21
             reminder balance feedback payment_link
             payment_plan installment_upcoming installment_overdue installment_weekly
             installment_debit_failed installment_receipt].freeze

  belongs_to :participant
  belongs_to :schedule_entry, optional: true
  belongs_to :payment_installment, optional: true

  validates :kind, inclusion: { in: KINDS }

  scope :automatic, -> { where(manual: false) }
  # Le journal se lit du plus RÉCENT au plus ancien : la question qui l'ouvre est
  # toujours « qu'est-ce qui est parti depuis hier ? ». `id` départage deux lignes
  # de la même seconde (un envoi en lot les pose à la milliseconde près).
  scope :recent_first, -> { order(sent_at: :desc, id: :desc) }

  # Échéancier (Weekly Academy 2026-12-16) : la relance d'une échéance en
  # retard se RÉPÈTE chaque semaine : une ligne automatique par envoi. Le
  # verrou sur l'échéance empêche deux passages du job de la poser deux fois ;
  # rien ne part si une relance de retard est déjà partie dans la fenêtre.
  def self.record_follow_up!(participant:, installment:, kind:, on: Date.current, within: 7)
    installment.with_lock do
      recent = automatic.where(payment_installment: installment, kind: Academio::InstallmentFollowUp::KINDS)
                        .where(sent_at: (on - (within - 1)).beginning_of_day..)
      if recent.exists?
        false
      else
        create!(participant: participant, kind: kind.to_s, payment_installment: installment, sent_at: Time.current)
        true
      end
    end
  end

  # Renvoie true si l'email n'avait pas encore été envoyé (→ à envoyer), false sinon.
  # Ne regarde QUE les envois automatiques : un renvoi manuel ne consomme pas le
  # jeton d'idempotence, et ne le pose pas non plus.
  def self.record_once!(participant:, kind:, schedule_entry: nil, payment_installment: nil)
    rec = automatic.find_or_create_by(participant: participant, kind: kind.to_s,
                                      schedule_entry: schedule_entry,
                                      payment_installment: payment_installment) do |d|
      d.sent_at = Time.current
    end
    rec.previously_new_record?
  end

  # #1077 — l'idempotence D'UN GESTE MANUEL n'est pas celle d'un job. « Relancer
  # l'acompte » doit rester possible la semaine suivante ; ce qu'on interdit, c'est
  # le double clic et les deux personnes qui relancent la même journée. Renvoie true
  # si rien n'est encore parti AUJOURD'HUI.
  def self.record_once_today!(participant:, kind:, now: Time.current)
    return false if where(participant: participant, kind: kind.to_s)
                    .where(sent_at: now.beginning_of_day..now.end_of_day).exists?

    create!(participant: participant, kind: kind.to_s, sent_at: now)
    true
  end

  # Journalise un envoi FAIT À LA MAIN. Toujours une ligne de plus — deux relances
  # de paiement le même jour sont deux faits distincts, et c'est précisément ce
  # qu'on vient chercher quand quelqu'un dit « je n'ai rien reçu ».
  def self.record_manual!(participant:, kind:, schedule_entry: nil)
    create!(participant: participant, kind: kind.to_s, schedule_entry: schedule_entry,
            manual: true, sent_at: Time.current)
  end

  # ISC-1072 (#1170) — le projet de l'inscription concernée.
  def projet_garde_ecriture = participant&.bucket
end

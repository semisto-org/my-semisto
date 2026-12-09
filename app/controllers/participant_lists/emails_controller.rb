module ParticipantLists
  # LA SOUS-PAGE « EMAILS » DE L'OUTIL FORMATION (#1018, ISC-856/857).
  #
  # Terranova envoie cinq emails à une inscrite — la confirmation, le rappel de
  # séance, la relance de solde, la demande de retour, le lien de paiement — et
  # jusqu'ici AUCUN écran ne les montrait. Quand quelqu'un dit « je n'ai rien
  # reçu », le coordinateur n'avait ni la trace de ce qui était parti, ni le
  # moyen de renvoyer : il fallait ouvrir la console de production.
  #
  # L'écran répond à trois questions, dans cet ordre :
  #   1. QU'EST-CE QUI EST PARTI ? — le journal, du plus récent au plus ancien.
  #   2. QUI A REÇU QUOI ? — la matrice participant × type, d'un coup d'œil.
  #   3. QU'EST-CE QUI VA PARTIR ? — les dates J-7 / J+1 des séances à venir,
  #      calculées par la RÈGLE DU JOB (`AcademyLifecycleEmailsJob`), jamais par
  #      une seconde règle recopiée ici.
  #
  # Règle Michael du 2026-09-01 (epic #1013) : ce qu'un coordinateur doit voir
  # dans sa fonction se lit depuis l'outil, PAR APPARTENANCE AU PROJET, sans
  # grant de lentille. La garde est celle de la spine — `visible_recording!`.
  #
  # LECTURE PURE. Les gestes qui envoient vivent ailleurs, en POST : sur
  # l'inscription (`ParticipantsController#resend_confirmation`), et depuis
  # 2026-10-24 les emails écrits aux participant·es (`MessagesController`) et
  # leur rattrapage (`CatchUpsController`), que cette page liste en tête.
  class EmailsController < ApplicationController
    include VersEcranReact

    before_action :require_hub

    def index
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      raise ActiveRecord::RecordNotFound unless @list.bucket.academy?

      vers_ecran_react(@list, "emails", garder: %i[kind participant])
    end
  end
end

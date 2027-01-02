module Public
  # Academio — INSCRIPTION PUBLIQUE (non authentifiée). Chemin d'ÉCRITURE dédié : il
  # N'hérite PAS de Public::BaseController (lecture seule) ni de la pile authentifiée.
  # La sécurité tient à : jeton d'inscription non devinable, CSRF via le formulaire,
  # portée limitée à UNE liste de participants, et gate `registration_open?`. Aucune
  # donnée d'autres inscrits n'est exposée. Crée un Contact + un Participant (source
  # form) + les packs choisis + un paiement en attente (acompte/intégral). Si Stripe est
  # configuré et qu'un montant est dû, redirige vers Stripe Checkout avec le mode de
  # paiement choisi (Bancontact, carte ou virement bancaire).
  class RegistrationsController < ActionController::Base
    # Version des CGV/politique de confidentialité acceptées — persistée dans
    # form_data avec l'horodatage (preuve de consentement). À bumper quand les
    # contenus de config/locales/fr.yml → public.legal.* changent.
    TERMS_VERSION = "2026-12-16".freeze

    layout "public"
    helper AdministratioHelper # eur_cents pour formater les montants
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_list
    # Le contrôle d'un code promo est public : on borne les essais, pour qu'on ne
    # devine pas les codes du hub en les essayant tous.
    rate_limit to: 30, within: 10.minutes, only: :promo_code,
      with: -> { render json: { valid: false, message: t("public.inscription.promo.too_many") }, status: :too_many_requests }

    def show
      return render(:closed, status: :ok) unless @list.registration_open?

      render(:full, status: :ok) if @list.sold_out?
    end

    def create
      return render(:closed, status: :ok) unless @list.registration_open?

      # #704 — re-soumettre le formulaire est le SEUL geste que l'app offre pour
      # changer de moyen de paiement (Bancontact abandonné → virement) : c'est un
      # parcours légitime, pas une maladresse. On ne le refuse donc pas sèchement,
      # ce qui laisserait la personne sans issue — on la renvoie sur SON
      # inscription, dont la page de paiement propose les trois modes. Ce qui est
      # refusé, c'est le second participant, le second paiement et le second e-mail.
      if form_params[:email].present? && (existing = existing_registration(form_params[:email]))
        return resume_existing_registration(existing)
      end

      # 2026-11-27 — une session pleine ne prend plus personne, même si le
      # formulaire a été ouvert avant que la dernière place parte.
      return render(:full, status: :unprocessable_entity) if @list.sold_out?

      @category = pick_category
      if @category&.full?
        flash.now[:alert] = t("public.inscription.category_full")
        return render(:show, status: :unprocessable_entity)
      end
      # Pack multi-personnes (ex. Duo) : le nom de chaque accompagnant·e est requis,
      # et les places des tarifs regroupés doivent suffire (capacité par personne).
      if companions_needed.positive? && companions.size != companions_needed
        flash.now[:alert] = t("public.inscription.companions_required", count: companions_needed)
        return render(:show, status: :unprocessable_entity)
      end
      unless packs_have_capacity?
        flash.now[:alert] = t("public.inscription.category_full")
        return render(:show, status: :unprocessable_entity)
      end
      # Un Duo quand il ne reste qu'une place : on dit combien il en reste.
      if (left = @list.seats_left) && left < 1 + companions_needed
        flash.now[:alert] = t("public.inscription.seats_left_only", count: left)
        return render(:show, status: :unprocessable_entity)
      end
      if form_params[:contact_name].blank? || form_params[:email].blank? || form_params[:phone].blank?
        flash.now[:alert] = t("public.inscription.missing_fields")
        return render(:show, status: :unprocessable_entity)
      end
      # CGV + politique de confidentialité : acceptation obligatoire (horodatée).
      if form_params[:terms] != "1"
        flash.now[:alert] = t("public.inscription.terms_required")
        return render(:show, status: :unprocessable_entity)
      end
      # 2026-12-16 — payer en plusieurs fois : seulement si la session l'autorise,
      # avec l'engagement coché, et par un moyen que Stripe peut prélever ensuite.
      if installments_requested?
        error = if !@activity.installments_allowed? then "echeancier.errors.self_service_unavailable"
        elsif form_params[:installments_commitment] != "1" then "echeancier.errors.self_service_commitment"
        elsif Stripe.configured? && !Payment::SAVABLE_METHODS.include?(form_params[:payment_method]) then "echeancier.errors.self_service_method"
        end
        if error
          flash.now[:alert] = t(error)
          return render(:show, status: :unprocessable_entity)
        end
      end
      # Covoiturage (cherche/propose) : la localité de départ est requise pour la carte.
      if form_params[:carpooling].in?(%w[seeking offering]) && form_params[:departure_city].blank?
        flash.now[:alert] = t("public.inscription.departure_required")
        return render(:show, status: :unprocessable_entity)
      end

      # Academy (2026-10-09) — la question libre, quand le type la rend obligatoire.
      if registration_question.present? && @activity.training_type.registration_question_required &&
         form_params[:registration_answer].blank?
        flash.now[:alert] = t("public.inscription.question_required", question: registration_question)
        return render(:show, status: :unprocessable_entity)
      end

      # Academy (2026-10-07) — un code promo tapé mais refusé arrête l'inscription :
      # la personne a voulu une réduction, on ne lui fait pas payer le plein tarif
      # en silence. Un champ vide, lui, ne demande rien.
      begin
        @promo = checked_promo(form_params[:promo_code]) if form_params[:promo_code].present?
      rescue PromoCode::Refused => e
        flash.now[:alert] = t("public.inscription.promo.refused.#{e.reason}")
        return render(:show, status: :unprocessable_entity)
      end

      # #704 — une inscription est TOUT ou RIEN. L'invariant de spine peut refuser
      # un·e accompagnant·e en cours de route ; sans transaction, la personne
      # principale resterait inscrite à moitié, sans paiement ni e-mail.
      ApplicationRecord.transaction { register! }
      # Weekly Academy 2026-12-16 : l'équipe Academy l'apprend tout de suite.
      NewRegistrationAlertJob.perform_later(@registration_recording.id)

      # Un montant est dû + Stripe configuré → redirection vers Stripe Checkout avec le
      # mode choisi (Bancontact, carte, virement). Sinon, page de remerciement classique.
      if @pending_payment&.payable? && Stripe.configured? && Payment::CHECKOUT_METHODS.include?(form_params[:payment_method])
        session = @pending_payment.start_checkout!(
          method: form_params[:payment_method],
          success_url: public_registration_confirmation_url(@list.registration_token,
            payment: @pending_payment.pay_token, from: "stripe"),
          cancel_url: public_registration_confirmation_url(@list.registration_token,
            payment: @pending_payment.pay_token)
        )
        return redirect_to(session.url, allow_other_host: true) if session
        # Stripe a refusé la session (mode non activé sur le compte, erreur API…) :
        # l'inscription est enregistrée, la page de remerciement explique et propose
        # le lien de paiement (mêmes 3 modes).
        flash[:alert] = t("public.inscription.checkout_failed")
      end

      # S'il reste un montant à régler, on porte le pay_token jusqu'à la page de
      # remerciement (via flash) pour y proposer le paiement en ligne.
      flash[:pay_token] = @pending_payment.pay_token if @pending_payment&.payable?
      redirect_to public_registration_confirmation_path(@list.registration_token)
    rescue ActiveRecord::RecordInvalid => e
      flash.now[:alert] = e.record.errors.full_messages.to_sentence
      render(:show, status: :unprocessable_entity)
    rescue PaymentPlan::Invalid => e
      # Le nombre de mensualités ne tient pas pour ce montant (code promo, tarif
      # changé) : la transaction a tout défait, on le dit.
      flash.now[:alert] = e.message
      render(:show, status: :unprocessable_entity)
    rescue PromoCode::Refused => e
      # La dernière utilisation prise entre le contrôle et l'inscription : la
      # transaction a tout défait, on le dit.
      flash.now[:alert] = t("public.inscription.promo.refused.#{e.reason}")
      render(:show, status: :unprocessable_entity)
    end

    # Academy (2026-10-07) — le bouton « Appliquer » du code promo. Rend la
    # réduction pour que le formulaire recalcule ses montants ; la vérité reste
    # celle de `create`, qui recontrôle tout à la soumission.
    def promo_code
      return render(json: { valid: false }, status: :not_found) unless @list.registration_open?
      return render(json: { valid: false, message: t("public.inscription.full_title") }) if @list.sold_out?

      promo = checked_promo(params[:code])
      render json: { valid: true, message: t("public.inscription.promo.applied", summary: promo.summary) }
                     .merge(promo.public_payload)
    rescue PromoCode::Refused => e
      render json: { valid: false, message: t("public.inscription.promo.refused.#{e.reason}") }
    end

    def confirmation
      @activity = @list.activity
      # Paiement en ligne proposé sur la page de remerciement : pay_token porté par flash
      # (soumission sans Checkout) ou par l'URL de retour Stripe (`payment` + `from`).
      token = flash[:pay_token].presence || params[:payment].presence
      @payment = Payment.find_by(pay_token: token) if token
      @from_stripe = params[:from] == "stripe"
      @plausible_goal = true
    end

    private

    def load_list
      @list = ParticipantList.find_by(registration_token: params[:token])
      return head(:not_found) unless @list
      @activity = @list.activity
      return head(:not_found) unless @activity&.academy?

      # Les visites du formulaire vont au Plausible de semisto.org (parcours
      # d'inscription de la session, `Academio::RegistrationFunnel`).
      @plausible_session = @list.registration_token

      # Sessions (ScheduleEntry) de l'activité, en ordre chronologique — rappelées en
      # tête du formulaire pour que l'inscrit·e sache à quelles dates iel s'engage.
      @sessions = Recording.active
                           .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                           .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                           .where("se.starts_at IS NOT NULL")
                           .order(Arel.sql("se.starts_at ASC"))
                           .preload(:recordable)
                           .map(&:recordable)

      # Le champ « Code promo » n'apparaît que si un code actif vise cette activité.
      # Un code réservé à tout le TYPE d'activité (bon Semos « visite », bon-cadeau)
      # l'ouvre aussi (2026-12-09).
      active = PromoCode.where(hub_id: @activity.hub_id, active: true)
      @promo_offered = active.joins(:promo_code_activities).where(promo_code_activities: { project_id: @activity.id }).exists? ||
                       (@activity.training_type_id.present? && active.where(training_type_id: @activity.training_type_id).exists?)
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end

    def form_params
      params.require(:participant).permit(:contact_name, :email, :phone, :participant_category_id,
        :pricing, :carpooling, :departure_city, :departure_postal_code, :departure_country, :photo_consent,
        :remarks, :registration_answer, :referral_other, :membership_opt_in, :newsletter_opt_in, :terms,
        :payment_type, :payment_method, :promo_code, :installments_count, :installments_commitment, pack_ids: [], companion_names: [], companion_emails: [], referral_channels: [])
    end

    # Academy (2026-10-09) — la question libre posée par le type d'activité, ou "".
    def registration_question = @activity.training_type&.registration_question.to_s

    def referral_channels = ReferralChannel.clean(form_params[:referral_channels])

    def installments_requested? = form_params[:payment_type] == "installments"

    # Le code promo tapé, retrouvé dans le hub et contrôlé pour CETTE activité.
    # Lève PromoCode::Refused (inconnu, inactif, hors activité, hors dates, épuisé).
    def checked_promo(raw)
      promo = PromoCode.lookup(@activity.hub, raw)
      raise PromoCode::Refused, :unknown unless promo

      promo.check!(@activity)
    end

    # Le choix de tarif est UNIQUE au formulaire (`pricing` = "cat-<id>" ou
    # "pack-<id>") ; les anciens paramètres (`participant_category_id`, `pack_ids`)
    # restent acceptés (compat).
    def pick_category
      id = if form_params[:pricing].to_s.start_with?("cat-")
        form_params[:pricing].delete_prefix("cat-")
      else
        form_params[:participant_category_id]
      end
      @list.categories.find { |c| c.id.to_s == id.to_s } if id.present?
    end

    def selected_packs
      ids = if form_params[:pricing].to_s.start_with?("pack-")
        [ form_params[:pricing].delete_prefix("pack-") ]
      else
        Array(form_params[:pack_ids]).map(&:to_s)
      end.map(&:to_s)
      @list.packs.select { |p| ids.include?(p.id.to_s) }
    end

    # Accompagnant·e·s d'un pack multi-personnes : [{name:, email:}] — nom requis,
    # e-mail optionnel (s'il est donné, l'accompagnant·e reçoit aussi la confirmation
    # et l'accès My Semisto).
    def companions
      names = Array(form_params[:companion_names]).map { |n| n.to_s.strip }
      emails = Array(form_params[:companion_emails]).map { |e| e.to_s.strip.downcase }
      names.each_with_index.filter_map do |name, i|
        { name: name, email: emails[i].to_s } if name.present?
      end
    end

    def companions_needed
      selected_packs.sum { |p| p.seats - 1 }
    end

    # Chaque tarif regroupé par les packs choisis doit avoir assez de places
    # restantes pour les personnes couvertes (le quota est compté PAR personne).
    #
    # #1077 — `spots_left` compte désormais les places PRISES (acompte reçu) plus les
    # réservations de moins de 24 h. Une inscription abandonnée devant Stripe cesse
    # donc de bloquer une place au bout d'un jour, et celle de quelqu'un qui est en
    # train de payer reste tenue : c'est ce double mouvement qui évite à la fois de
    # survendre et de refuser une place à qui la paie.
    def packs_have_capacity?
      selected_packs.flat_map(&:expanded_categories).tally.all? do |category, needed|
        category.spots_left.nil? || category.spots_left >= needed
      end
    end

    # #1016 — retrouver la personne du hub par e-mail SANS tenir compte de la casse,
    # et la construire si elle n'existe pas. L'invariant modèle
    # `Contact#email_free_in_hub` refuse désormais de POSER un e-mail déjà porté par
    # un autre contact du hub ; une recherche sensible à la casse manquerait un
    # contact enregistré « Jean@X.be » et l'inscription publique se ferait refuser
    # au lieu de retrouver la personne. Sans e-mail, chaque inscrit·e est un contact
    # neuf (rien à dédoublonner).
    def find_or_build_person(hub, email)
      normalized = email.to_s.strip.downcase
      return hub.contacts.people.new if normalized.blank?

      Contact.person_by_email(hub, normalized) || # 2026-10-21 — et les adresses secondaires
        hub.contacts.people.new(email: normalized)
    end

    # #704 — l'inscription déjà en place pour cette adresse sur CETTE liste, ou nil.
    # Même lecture que l'invariant de spine (`Recording#participant_unique_in_list`),
    # à qui revient le dernier mot : recording actif, participant non annulé.
    def existing_registration(email)
      contact = find_or_build_person(@activity.hub, email)
      return nil unless contact.persisted?

      @list.recording.children.active
           .where(recordable_type: "Participant")
           .where(recordable_id: Participant.where(contact_id: contact.id)
                                            .where.not(status: "cancelled").select(:id))
           .order(:created_at).last&.recordable
    end

    # Reprendre plutôt que refuser : s'il reste quelque chose à régler, on ouvre la
    # page de paiement de CETTE inscription (les trois modes y sont offerts, et le
    # `Payment` existant est réutilisé tel quel). Sinon, il n'y a rien à reprendre :
    # on le dit sur le formulaire, sans page de remerciement trompeuse.
    def resume_existing_registration(participant)
      # With a payment plan, every installment has its pending payment: the one to
      # pay now is the first still due, not the last one created.
      payment = participant.payment_plan&.next_due_installment&.payment ||
                participant.payments.where(status: "pending").order(:created_at).last
      if payment&.payable?
        redirect_to public_payment_path(payment.pay_token),
          notice: t("public.inscription.already_registered_pay")
      else
        flash.now[:alert] = t("public.inscription.already_registered")
        render(:show, status: :unprocessable_entity)
      end
    end

    def register!
      hub = @activity.hub
      creator = @activity.members.first || hub.memberships.order(:created_at, :id).first&.user
      packs = selected_packs

      contact = find_or_build_person(hub, form_params[:email])
      first, last = split_name(form_params[:contact_name])
      contact.assign_attributes(kind: "person", first_name: first, last_name: last, phone: normalize_phone(form_params[:phone]))
      contact.save!

      # Sièges des packs multi-personnes, dépliés par tarif ([cat, cat] pour un Duo) :
      # l'inscrit·e prend le premier siège s'iel n'a pas choisi de tarif individuel,
      # les accompagnant·e·s prennent les suivants (capacité comptée par personne).
      pack_seats = packs.flat_map(&:expanded_categories)
      # #1076 — quand l'inscrit·e principal·e prend un siège DU PACK, sa place est
      # payée par le pack : on l'écrit (`pack_seat`) au lieu de le redécouvrir par
      # inférence trois écrans plus loin. Sans ce drapeau, `expected_cents`
      # additionnait le prix du siège au prix du pack et réclamait 980 € de plus
      # à quelqu'un qui avait tout payé. Un tarif individuel choisi explicitement
      # (`@category`) ne prend aucun siège : les packs restent additifs.
      took_pack_seat = @category.nil? && pack_seats.any?
      main_category = @category || pack_seats.shift

      # P.1 — l'accès My Semisto est activé par l'INVARIANT MODÈLE `Participant`
      # (after_create → Member.grant_portal_access_by_email!), qui couvre ce chemin
      # comme tous les autres. Plus de duplication ici (invariant projet, pas contrôleur).
      participant = Participant.new(
        contact: contact, participant_category: main_category, status: "registered", source: "form",
        pack_seat: took_pack_seat,
        carpooling: form_params[:carpooling].presence_in(Participant::CARPOOLINGS) || "none",
        departure_city: form_params[:departure_city].to_s, departure_postal_code: form_params[:departure_postal_code].to_s,
        departure_country: form_params[:departure_country].presence || "BE",
        photo_consent: form_params[:photo_consent] == "1",
        remarks: form_params[:remarks].to_s.strip,
        # La question est figée avec la réponse : la reformuler demain ne réécrit
        # pas ce à quoi la personne a répondu. Sans question, pas de réponse.
        registration_question: registration_question,
        registration_answer: (registration_question.present? ? form_params[:registration_answer].to_s.strip : ""),
        # 2026-12-24 : posée à toutes les activités, [] = demandé, sans réponse.
        referral_channels: referral_channels,
        referral_other: ReferralChannel.clean_other(referral_channels, form_params[:referral_other]),
        membership_opt_in: form_params[:membership_opt_in] == "1",
        newsletter_opt_in: form_params[:newsletter_opt_in] == "1",
        terms_accepted_at: Time.current,
        form_data: form_params.to_h.except("registration_answer", "referral_channels", "referral_other").merge("pack_ids" => packs.map(&:id), "terms_version" => TERMS_VERSION)
      )
      recording = Recording.compose!(bucket: @activity, creator: creator, parent: @list.recording,
        recordable: participant, title: contact.display_name)
      @registration_recording = recording

      packs.each { |pack| participant.registration_packs.create!(training_pack: pack, quantity: 1) }

      # Accompagnant·e·s (pack multi-personnes) : un vrai Participant chacun·e —
      # présences, carte covoiturage et capacité par personne. Covoiturage, départ,
      # photos et adhésion suivent l'inscrit·e principal·e (ils viennent ensemble) ;
      # la newsletter reste un consentement individuel (non donné ici → false).
      companions.each_with_index do |comp, index|
        # #704 — un·e accompagnant·e déjà inscrit·e activement sur cette liste ne
        # prend pas un second siège. Sans e-mail on ne peut identifier personne :
        # le contact est neuf à chaque fois, et il n'y a rien à dédoublonner.
        next if comp[:email].present? && existing_registration(comp[:email])

        comp_contact = find_or_build_person(hub, comp[:email])
        c_first, c_last = split_name(comp[:name])
        comp_contact.assign_attributes(kind: "person", first_name: c_first, last_name: c_last)
        comp_contact.save!

        # #1076 — le lien accompagnant·e → inscrit·e principal·e est porté par le
        # MODÈLE. Il ne vivait que dans `form_data["companion_of"]`, sous forme
        # d'e-mail : l'écran ne pouvait pas savoir que cette place était déjà payée,
        # et l'affichait « Rien reçu ». `pack_seat` suit (invariant du modèle).
        comp_participant = Participant.new(
          contact: comp_contact, participant_category: pack_seats[index], status: "registered", source: "form",
          companion_of_participant: participant, pack_seat: true,
          carpooling: participant.carpooling, departure_city: participant.departure_city,
          departure_postal_code: participant.departure_postal_code, departure_country: participant.departure_country,
          photo_consent: participant.photo_consent,
          membership_opt_in: participant.membership_opt_in, newsletter_opt_in: false,
          terms_accepted_at: participant.terms_accepted_at,
          form_data: { "companion_of" => participant.contact&.email.to_s, "terms_version" => TERMS_VERSION }
        )
        comp_recording = Recording.compose!(bucket: @activity, creator: creator, parent: @list.recording,
          recordable: comp_participant, title: comp_contact.display_name)
        comp_recording.record_event!(actor: creator, action: "registered") if creator

        comp_participant.deliver_confirmation_once!
      end

      # Code promo : la ligne est verrouillée le temps de l'inscription, et le
      # plafond recontrôlé — deux personnes ne prennent pas la dernière utilisation.
      if @promo
        @promo.lock!
        @promo.check!(@activity)
        if @promo.gift_voucher
          # 2026-12-09 : un BON-CADEAU règle la place : un paiement déjà reçu (par
          # l'acheteur·euse du bon), pas une réduction. Une place, sans pack.
          raise PromoCode::Refused, :voucher_with_pack if packs.any?

          participant.update!(promo_code: @promo)
          @promo.gift_voucher.redeem!(participant, gross_amount_cents(packs))
        else
          participant.update!(promo_code: @promo, discount_cents: @promo.discount_for(gross_amount_cents(packs)))
        end
      end

      amount = payment_amount_cents(packs, discount_cents: participant.discount_cents + participant.paid_cents)
      if amount.positive? && installments_requested?
        # 2026-12-16 — payer en plusieurs fois : l'échéancier naît ici, et la
        # première mensualité est le paiement que Stripe encaisse tout de suite.
        plan = PaymentPlan.define_self_service!(participant, count: form_params[:installments_count].to_i,
                                                amount_cents: amount, already_paid_cents: participant.paid_cents)
        @pending_payment = plan.first_due_installment&.payment
      elsif amount.positive?
        deposit = form_params[:payment_type] == "deposit"
        @pending_payment = participant.payments.create!(amount_cents: amount, status: "pending", kind: deposit ? "deposit" : "full")
      end

      recording.record_event!(actor: creator, action: "registered") if creator

      # Email de confirmation (si le type d'activité l'active), une seule fois.
      # 2026-12-24 : qui part payer par carte ou Bancontact le reçoit une fois le
      # paiement arrivé, sinon l'e-mail réclamait ce qui était réglé une minute plus tard.
      if pays_right_away?
        RegistrationConfirmationJob.set(wait: Participant::CONFIRMATION_HOLD).perform_later(participant.id)
      else
        participant.deliver_confirmation_once!
      end
    end

    # La personne part chez Stripe avec un moyen encaissé tout de suite. Un virement
    # prend des jours : son e-mail, qui redonne l'IBAN, part sans attendre.
    def pays_right_away?
      @pending_payment&.payable? && Stripe.configured? && form_params[:payment_method].in?(%w[card bancontact])
    end

    # Montant à régler (cents) : catégorie + packs, en intégral ou en acompte.
    # Avec un code promo, l'intégral est le prix réduit ; l'acompte ne change pas,
    # c'est le SOLDE qui baisse — sauf si l'acompte dépassait le prix réduit.
    def payment_amount_cents(packs, discount_cents: 0)
      deposit = form_params[:payment_type] == "deposit"
      cat = if @category
        deposit && @category.deposit_cents.to_i.positive? ? @category.deposit_cents : @category.price_cents.to_i
      else
        0
      end
      packs_total = packs.sum { |p| deposit && p.deposit_cents.to_i.positive? ? p.deposit_cents : p.price_cents.to_i }
      [ cat + packs_total, gross_amount_cents(packs) - discount_cents ].min
    end

    # Le prix COMPLET de l'inscription (tarif choisi + packs) — ce sur quoi porte
    # un code promo. Même lecture que `Participant#gross_expected_cents`.
    def gross_amount_cents(packs)
      @category&.price_cents.to_i + packs.sum { |p| p.price_cents.to_i }
    end

    # Les gens tapent « 0470 12 34 56 » (format national belge) : on enregistre au
    # format international, code pays ajouté et 0 initial supprimé (+32470123456).
    # Les numéros déjà internationaux (+…, 00…) sont conservés tels quels.
    def normalize_phone(raw)
      compact = raw.to_s.gsub(/[\s.\-\/()]/, "")
      return "" if compact.blank?
      return "+#{compact[2..]}" if compact.start_with?("00")
      return "+32#{compact[1..]}" if compact.match?(/\A0[1-9]/)
      compact
    end

    def split_name(full)
      parts = full.to_s.strip.split(/\s+/)
      [ parts.first, parts.drop(1).join(" ").presence ]
    end
  end
end

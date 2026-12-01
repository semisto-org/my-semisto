module Public
  # Semisto Experience (2026-10-07) — LE LIEN PERSONNEL d'un formateur invité
  # (non authentifié). Chemin d'ÉCRITURE dédié, comme l'inscription publique :
  # il n'hérite PAS de Public::BaseController (lecture seule).
  #
  # La sécurité tient à : un jeton long et non devinable par formateur
  # (`ExperienceTrainer#token`, régénérable), le CSRF du formulaire, et une
  # portée limitée à CE formateur — il ne voit que les dates ouvertes de son
  # hub et SES propositions, jamais celles des autres.
  class ExperienceController < ActionController::Base
    layout "public"
    helper AdministratioHelper # eur_cents
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_trainer
    before_action :load_proposal, only: %i[edit update withdraw]

    def show
      @slots = open_slots
      @proposals = @trainer.experience_proposals.includes(:experience_slot).recent_first
      @agreement = current_agreement
    end

    def agreement
      @agreement = current_agreement
    end

    def new
      @slot = open_slots.find { |s| s.id == params[:slot_id].to_i }
      return redirect_to(public_experience_path(@trainer.token), alert: t("public.experience.slot_unavailable")) unless @slot

      @agreement = current_agreement
      @proposal = @hub.experience_proposals.new(experience_slot: @slot, experience_trainer: @trainer,
                                                min_participants: ExperienceProposal::DEFAULT_MIN_PARTICIPANTS, max_participants: 15,
                                                billing_name: @trainer.name,
                                                what_to_bring: t("public.experience.form.what_to_bring_default"))
    end

    def create
      @agreement = current_agreement
      @proposal = @hub.experience_proposals.new(proposal_params.merge(experience_trainer: @trainer))
      @slot = @proposal.experience_slot
      return redirect_to(public_experience_path(@trainer.token), alert: t("public.experience.slot_unavailable")) unless @slot&.hub_id == @hub.id

      @proposal.accept_agreement!(@agreement) if @agreement && params[:accept_agreement] == "1"
      if @agreement.nil?
        flash.now[:alert] = t("public.experience.no_agreement")
        render :new, status: :unprocessable_entity
      elsif @proposal.agreement_accepted_at.nil?
        flash.now[:alert] = t("public.experience.agreement_required")
        render :new, status: :unprocessable_entity
      elsif @proposal.save
        ExperienceMailer.proposal_received(@proposal).deliver_later
        ExperienceMailer.proposal_acknowledged(@proposal).deliver_later
        redirect_to public_experience_path(@trainer.token), notice: t("public.experience.created", date: l(@slot.date, format: :long))
      else
        flash.now[:alert] = @proposal.errors.full_messages.to_sentence
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      @slot = @proposal.experience_slot
      @agreement = @proposal.experience_agreement
    end

    def update
      @slot = @proposal.experience_slot
      @agreement = @proposal.experience_agreement
      # La date d'une proposition ne change pas : on en dépose une autre.
      if @proposal.update(proposal_params.except(:experience_slot_id))
        redirect_to public_experience_path(@trainer.token), notice: t("public.experience.updated")
      else
        flash.now[:alert] = @proposal.errors.full_messages.to_sentence
        render :edit, status: :unprocessable_entity
      end
    end

    def withdraw
      @proposal.withdraw!
      redirect_to public_experience_path(@trainer.token), notice: t("public.experience.withdrawn")
    end

    private

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end

    def load_trainer
      @trainer = ExperienceTrainer.includes(:contact, :hub).find_by(token: params[:token].to_s)
      return head(:not_found) unless @trainer

      @hub = @trainer.hub
    end

    # Une proposition se corrige ou se retire tant qu'elle est déposée et que la
    # date accepte encore des propositions ; ensuite, la coordination tranche.
    def load_proposal
      @proposal = @trainer.experience_proposals.find_by(id: params[:id])
      return head(:not_found) unless @proposal
      return if @proposal.editable_by_trainer?

      redirect_to public_experience_path(@trainer.token), alert: t("public.experience.locked")
    end

    def open_slots
      @hub.experience_slots.upcoming.chronological.includes(:training_location).select(&:accepting_proposals?)
    end

    def current_agreement = ExperienceAgreement.current_for(@hub)

    def proposal_params
      params.require(:experience_proposal).permit(*ExperienceProposal::EDITABLE_ATTRIBUTES)
    end
  end
end

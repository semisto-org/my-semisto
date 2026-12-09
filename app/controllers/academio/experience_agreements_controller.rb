module Academio
  # Semisto Experience (2026-10-07) — LA CONVENTION que les formateurs acceptent
  # en proposant. Publier un texte crée une nouvelle version ; les propositions
  # déjà déposées gardent la leur.
  class ExperienceAgreementsController < InterfaceController
    self.interface_key = "academio"

    def show
      return redirige_vers_react # la convention est en React (`/app/academy/experience/convention`)

      @agreement = ExperienceAgreement.current_for(current_hub)
      @versions = current_hub.experience_agreements.order(version: :desc).includes(:published_by)
    end

    def create
      agreement = current_hub.experience_agreements.new(body: params.require(:experience_agreement)[:body],
                                                        published_by: Current.user)
      if agreement.save
        redirect_to academio_experience_agreement_path, notice: t("flash.experience_agreements.created", version: agreement.version)
      else
        redirect_to academio_experience_agreement_path, alert: agreement.errors.full_messages.to_sentence
      end
    end
  end
end

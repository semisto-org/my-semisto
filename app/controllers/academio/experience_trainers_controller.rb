module Academio
  # Semisto Experience (2026-10-07) — les FORMATEURS INVITÉS et leur lien
  # personnel (Academy › Experience › Formateurs). On invite un contact de
  # l'annuaire (ou une personne nouvelle, rangée dans l'annuaire Academy) ;
  # son lien se copie ou part par email.
  class ExperienceTrainersController < InterfaceController
    self.interface_key = "academio"

    def index
      return redirige_vers_react # les formateurs invités sont en React (`/app/academy/experience/formateurs`)

      @trainers = current_hub.experience_trainers.includes(:contact, :experience_proposals)
                             .sort_by { |t| t.name.to_s.downcase }
      invited = @trainers.map(&:contact_id)
      @candidates = Contact.animateurs_proposables(current_hub).where.not(id: invited)
    end

    def create
      contact = params[:contact_id].present? ? current_hub.contacts.find(params[:contact_id]) : new_contact!
      trainer = ExperienceTrainer.for_contact!(hub: current_hub, contact: contact, invited_by: Current.user)
      redirect_to academio_experience_trainers_path(anchor: "trainer-#{trainer.id}"),
                  notice: t("flash.experience_trainers.created", name: trainer.name)
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_experience_trainers_path, alert: e.record.errors.full_messages.to_sentence
    end

    def send_invitation
      trainer = current_hub.experience_trainers.find(params[:id])
      return redirect_to(academio_experience_trainers_path, alert: t("academio.experience.trainers.no_email")) if trainer.email.blank?

      ExperienceMailer.invitation(trainer).deliver_later
      trainer.update!(invitation_sent_at: Time.current)
      redirect_to academio_experience_trainers_path(anchor: "trainer-#{trainer.id}"),
                  notice: t("flash.experience_trainers.sent", email: trainer.email)
    end

    # Couper l'ancien lien (transmis par erreur, par exemple) et en donner un neuf.
    def regenerate_link
      trainer = current_hub.experience_trainers.find(params[:id])
      trainer.regenerate_token
      redirect_to academio_experience_trainers_path(anchor: "trainer-#{trainer.id}"),
                  notice: t("flash.experience_trainers.regenerated", name: trainer.name)
    end

    private

    def new_contact!
      p = params.require(:contact).permit(:first_name, :last_name, :email)
      # Une adresse déjà connue de l'annuaire : on invite ce contact, sans doublon.
      existing = p[:email].present? && current_hub.contacts.people.find_by("LOWER(contacts.email) = ?", p[:email].strip.downcase)
      existing || current_hub.contacts.create!(kind: "person", first_name: p[:first_name], last_name: p[:last_name], email: p[:email])
    end
  end
end

# Semisto Experience — la DEMANDE DE COTISATION au formateur retenu (Michael,
# 2026-10-13 ; convention v2, art. 2 : animer implique d'être membre).
#
# Quand la coordination retient la proposition d'un formateur qui n'est pas en
# ordre dans le hub : son Member est retrouvé ou créé (lié au contact), son
# adhésion « adhérent » créée au besoin, et la cotisation `pending` de l'année
# ouverte avec son lien de paiement — par le chemin du renouvellement
# (MemberEnrollment#open_next_fee!). Le lien part dans l'email « Ta proposition
# est retenue », pas dans un email de plus.
#
# Idempotente : une cotisation déjà en attente est reprise telle quelle. Rien
# ne bloque le choix : sans email ni barème, on journalise et on s'arrête.
module Experience
  class MembershipRequest
    def initialize(trainer)
      @trainer = trainer
      @hub = trainer.hub
      @contact = trainer.contact
    end

    # La cotisation en attente (créée ou déjà là), ou nil si rien n'est à demander.
    def call
      return nil if @trainer.asbl_member? || @contact.email.blank?

      enrollment = enrollment!
      pending = enrollment.next_pending_fee
      return pending if pending

      fee = enrollment.open_next_fee!
      fee&.update_column(:requested_at, Time.current)
      fee
    rescue ActiveRecord::RecordInvalid => e
      Rails.logger.warn("[Experience::MembershipRequest] formateur ##{@trainer.id} : #{e.message}")
      nil
    end

    private

    def enrollment!
      ActiveRecord::Base.transaction do
        member = @trainer.member || Member.for_email!(@contact.email, name: @contact.display_name)
        @contact.update!(member: member) if @contact.member_id.nil?
        @hub.member_enrollments.find_or_create_by!(member: member) do |e|
          e.membership_type = "adherent"
          e.joined_on = Date.current
        end
      end
    end
  end
end

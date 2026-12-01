module MySemisto
  # Espace « Membre de l'association » (Epic #355, sorti du profil le 2026-07-23) :
  #   show             → l'adhésion du membre (statut, cotisation, devenir effectif)
  #                      + les Assemblées Générales de ses périodes de membre effectif.
  #   request_effectif → demande de statut effectif, décidée à la prochaine AG.
  class MembershipController < BaseController
    before_action :require_asbl_member!
    def show
      @member = current_member
      @enrollments = @member.member_enrollments.associatives
        .includes(:hub, membership_fees: :payments, membership_type_changes: [], effectif_requests: [])
      # Lien de paiement de la cotisation à régler, par adhésion — pour payer
      # directement depuis l'interface (retour Michael : ne pas dépendre de l'email).
      @pay_urls = @enrollments.each_with_object({}) do |enrollment, urls|
        fee = enrollment.membership_fees.find { |f| f.status == "pending" }
        payment = fee&.payments&.find { |p| p.status == "pending" && p.amount_cents.to_i.positive? }
        urls[enrollment.id] = payment_page_url(payment.pay_token) if payment
      end
      # Un effectif voit les AG qui tombent dans une de ses périodes de statut effectif.
      @accessible_assemblies = @enrollments.flat_map do |enrollment|
        enrollment.hub.general_assemblies.with_attached_documents
          .select { |assembly| enrollment.effectif_on?(assembly.held_on) }
      end.uniq.sort_by(&:held_on).reverse
    end

    # Epic #355 (P6) — demande « devenir membre effectif » : enregistrée pour décision
    # à la prochaine AG. Email de confirmation au demandeur + notification aux admins
    # du hub. Jamais deux demandes en attente.
    def request_effectif
      enrollment = current_member.member_enrollments.associatives.find(params[:enrollment_id])
      if enrollment.membership_type == "effectif"
        return redirect_to my_semisto_membership_path, alert: t("my_semisto.membership.already_effectif")
      end
      if enrollment.effectif_requests.pending.exists?
        return redirect_to my_semisto_membership_path, alert: t("my_semisto.membership.request_already_pending")
      end

      request = enrollment.effectif_requests.create!(hub: enrollment.hub, motivation: params[:motivation].to_s.presence)
      MembershipMailer.effectif_request_confirmation(request).deliver_later
      enrollment.hub.memberships.where(role: "admin").includes(:user).find_each do |membership|
        MembershipMailer.effectif_request_admin_alert(request, membership.user).deliver_later
      end

      next_assembly = GeneralAssembly.next_for(enrollment.hub)
      notice = if next_assembly
        t("my_semisto.membership.request_sent_with_ag", date: l(next_assembly.held_on, format: :long))
      else
        t("my_semisto.membership.request_sent_no_ag")
      end
      redirect_to my_semisto_membership_path, notice: notice
    end

    private

    # URL ABSOLUE de la page de paiement (`/pay/:token`) sur l'app principale
    # (app.semisto.org), PAS sur le host portail (my.semisto.org) où /pay est
    # capté par le catch-all. Dérivée du host mailer, comme les liens des emails.
    def payment_page_url(token)
      host = ActionMailer::Base.default_url_options[:host].to_s.presence || "localhost"
      scheme = host.start_with?("localhost") ? "http" : "https"
      port = ActionMailer::Base.default_url_options[:port]
      "#{scheme}://#{host}#{port ? ":#{port}" : ''}/pay/#{token}"
    end
  end
end

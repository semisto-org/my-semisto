module MySemisto
  # Espace « Membre de l'association » (Epic #355, sorti du profil le 2026-07-23) :
  #   show             → l'adhésion du membre (statut, cotisation, devenir effectif)
  #                      + les Assemblées Générales de ses périodes de membre effectif.
  #   request_effectif → demande de statut effectif, décidée à la prochaine AG.
  class MembershipController < BaseController
    before_action :require_asbl_member!
    def show
      return if redirige_vers_react

      @member = current_member
      @enrollments = @member.member_enrollments.associatives
        .includes(:hub, membership_fees: :payments, membership_type_changes: [], effectif_requests: [])
      # Lien de paiement de la cotisation à régler, par adhésion — pour payer
      # directement depuis l'interface (retour Michael : ne pas dépendre de l'email).
      @pay_urls = @enrollments.each_with_object({}) do |enrollment, urls|
        fee = enrollment.membership_fees.find { |f| f.status == "pending" }
        payment = fee&.payments&.find { |p| p.status == "pending" && p.amount_cents.to_i.positive? }
        urls[enrollment.id] = Payment.page_url(payment.pay_token) if payment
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
      # Une candidature à l'AG est un geste de la personne : pas en prise
      # d'identité (comme l'API v2).
      if impersonating?
        return redirect_to my_semisto_membership_path, alert: t("my_semisto.membership.impersonation_refused")
      end

      enrollment = current_member.member_enrollments.associatives.find(params[:enrollment_id])
      _request, notice = EffectifRequest.submit!(enrollment, motivation: params[:motivation])
      redirect_to my_semisto_membership_path, notice: notice
    rescue EffectifRequest::Refused => e
      redirect_to my_semisto_membership_path, alert: e.message
    end
  end
end

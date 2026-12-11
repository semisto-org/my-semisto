# Administratio — les MEMBRES de l'ASBL du hub (Epic #355, P2). Liste des adhésions
# (MemberEnrollment) avec type + statut de cotisation, changement de type journalisé,
# ajout manuel, promotion de contacts en adhérents (unitaire ou en masse) et création
# du compte utilisateur Terranova. Hub-scopé via `current_hub.member_enrollments`.
#
# 2026-11-01 (Michael) — tableau « façon Airtable » : colonnes choisies par
# personne, sans pagination, cotisations à régler totalisées en pied. Un membre
# s'ouvre dans le panneau latéral (`show`) ; changer son type, marquer sa
# cotisation payée et tenir son registre s'y font aussi (Administratio::DrawerEditing).
# La date d'adhésion et le domicile se corrigent depuis leur cellule (`champ`).
class Administratio::MembersController < Administratio::BaseController
  include MemberEmailsManagement
  include Administratio::DrawerEditing

  CHAMPS_EN_LIGNE = %w[joined_on address].freeze

  before_action :set_enrollment, only: %i[show champ edit_type change_type create_user_account edit_fee mark_fee_paid send_fee_reminder edit_registry update_registry
                                          edit_emails add_email remove_email resend_email primary_email]

  # #98 (sécurité) — les adresses d'un membre : admins du hub, et jamais celles
  # d'une personne qui a un compte (elle les gère dans « Mon compte »).
  GESTES_ADRESSES = %i[edit_emails add_email remove_email resend_email primary_email].freeze
  before_action :garder_adresses, only: GESTES_ADRESSES

  # A17 (sécurité) : la promotion de contacts et les envois en masse écrivent à
  # des dizaines de personnes au nom de l'ASBL : admins du hub (comme l'API).
  GESTES_DE_MASSE = %i[from_contacts promote_contacts fee_campaign conversion_value_emails conversion_invitations].freeze
  before_action :garder_gestes_de_masse, only: GESTES_DE_MASSE

  # P3 — la campagne 2026 met tout le monde en ordre jusqu'à la fin de l'année.
  # La boucle vit dans `MembershipFeeCampaign` (partagée avec l'API).
  CAMPAIGN_PERIOD_END = MembershipFeeCampaign::PERIOD_END

  def index
    @membership_type = params[:membership_type].presence
    @fee_status      = params[:fee_status].presence
    # La liste est en React (`/app/administratif/membres`, API `my/administratif/membres`) : mêmes
    # filtres, mêmes noms de paramètres. La structure et le membre ouvert sont ceux que le HUB connaît
    # (une structure ou une adhésion d'ailleurs ne s'emporte pas), un type ou une cotisation inconnus tombent.
    set_structure_filter
    piece = (current_hub.member_enrollments.find_by(id: params[:piece])&.id if params[:piece].present?)
    return if redirige_vers_react(structure_id: @filter_structure&.id, piece: piece,
                                  membership_type: @membership_type.presence_in(MemberEnrollment::MEMBERSHIP_TYPES),
                                  fee_status: @fee_status.presence_in(MemberEnrollment::FEE_STATUSES))
    # P6 — demandes « devenir effectif » en attente : bandeau de décision en tête
    # de liste (accepter à la date de l'AG / décliner).
    @pending_requests = current_hub.effectif_requests.pending
      .includes(member_enrollment: :member).order(:created_at)
    @next_assembly = GeneralAssembly.next_for(current_hub)

    # #405 — filtre par structure : on adhère à UNE structure du hub.
    set_structure_filter
    scope = current_hub.member_enrollments.includes({ member: :secondary_emails }, :membership_fees, :membership_type_changes)
    scope = scope.where(membership_type: @membership_type) if @membership_type
    scope = scope.where(structure_id: @filter_structure.id) if @filter_structure

    all = scope.sort_by { |e| e.member.name.to_s.downcase }
    all = all.select { |e| e.fee_status.to_s == @fee_status } if @fee_status

    @counts_by_type = current_hub.member_enrollments.group(:membership_type).count
    @counts_by_fee_status = MemberEnrollment.fee_status_counts(current_hub.member_enrollments)

    # 2026-11-01 — plus de pagination : tous les membres du filtre.
    @total_count = all.size
    @enrollments = all
    @fee_due_total = all.sum { |e| e.membership_fees.find { |f| f.status == "pending" }&.amount_cents.to_i }
    @piece = current_hub.member_enrollments.find_by(id: params[:piece]) if params[:piece].present?

    @users_by_member_id = User.where(member_id: all.map(&:member_id)).index_by(&:member_id)

    # #413 — l'état de la campagne de conversion, pour libeller ses deux gestes.
    @conversion = OfferedMembershipConversion.new(current_hub)
  end

  # La fiche d'un membre, dans le panneau latéral du tableau ; hors panneau, la
  # liste la rouvre (`?piece=`).
  def show
    redirect_to administratio_members_path(piece: @enrollment.id) unless drawer_request?
  end

  # La date d'adhésion ou le domicile (registre), depuis leur cellule.
  def champ
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    brut = params[:value].to_s.strip
    message = if field == "address"
      if @enrollment.member.address.to_s.include?("\n") then t("administratio.members.tableau.adresse_fiche")
      elsif !@enrollment.member.update(address: brut) then @enrollment.member.errors.full_messages.to_sentence
      end
    else
      date = (brut.presence && Date.iso8601(brut) rescue :invalide)
      if date == :invalide || date.nil? then t("errors.messages.invalid")
      elsif !@enrollment.update(joined_on: date) then @enrollment.errors.messages_for(:joined_on).to_sentence.presence || @enrollment.errors.full_messages.to_sentence
      end
    end
    @enrollment.reload if message
    erreur = ({ field: field, message: "#{t("administratio.members.tableau.colonnes.#{field}")} : #{message}", valeur: params[:value] } if message)
    flux = [ turbo_stream.replace(helpers.dom_id(@enrollment, :rangee), partial: "rangee",
                                  locals: rangee_locals(@enrollment).merge(courante: params[:courante].present?, enregistre: (field unless erreur), erreur: erreur)) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) unless erreur
    render turbo_stream: flux, status: (erreur ? :unprocessable_entity : :ok)
  end

  # « Ajouter un membre » est un tiroir de l'écran React (nom, e-mail, type, date : les
  # quatre champs de ce formulaire). Un échec de `create` rend `new` sans passer ici.
  def new
    return if redirige_vers_react

    @enrollment = current_hub.member_enrollments.new(membership_type: "adherent", joined_on: Date.current)
  end

  # Ajout MANUEL d'un membre : nom + email → Member global (créé ou retrouvé) + adhésion.
  def create
    MemberEnrollment.enroll!(
      hub: current_hub, email: member_params[:email], name: member_params[:name],
      membership_type: enrollment_params[:membership_type], joined_on: enrollment_params[:joined_on]
    )
    redirect_to administratio_members_path, notice: t("flash.administratio_members.created")
  rescue ActiveRecord::RecordInvalid => e
    @enrollment = e.record.is_a?(MemberEnrollment) ? e.record : current_hub.member_enrollments.new
    @enrollment.errors.add(:base, e.record.errors.full_messages.to_sentence) unless e.record.is_a?(MemberEnrollment)
    render :new, status: :unprocessable_entity
  end

  # Changer le type est le geste « Changer le type » du tiroir de la fiche React (`?geste=type`). Le panneau
  # (Turbo Frame) reste servi, et un échec de `change_type` rend toujours ce formulaire v1.
  def edit_type
    redirige_vers_react(id: @enrollment.id) unless turbo_frame_request?
  end

  # Changement de type daté — chemin canonique `change_type!` (journalisé, P1).
  def change_type
    new_type     = params.require(:member_enrollment)[:membership_type]
    effective_on = params[:member_enrollment][:effective_on].presence || Date.current
    @enrollment.change_type!(new_type, effective_on: effective_on.to_date)
    return render_drawer_saved(@enrollment.reload, "administratio/members/show") if drawer_request?
    redirect_to administratio_members_path, notice: t("flash.administratio_members.type_changed")
  rescue ActiveRecord::RecordInvalid
    render :edit_type, status: :unprocessable_entity
  end

  # Gouvernance (priorité 4) — ce que le registre des membres demande : le
  # domicile du membre, et la décision de sortie datée (démission, exclusion…).
  # Le domicile et la sortie sont le geste « Domicile et sortie » du tiroir (`?geste=registre`).
  def edit_registry
    redirige_vers_react(id: @enrollment.id) unless turbo_frame_request?
  end

  # 2026-10-21 — les adresses du membre (voir `MemberEmail`) : une principale où
  # partent les notifications, des secondaires qui ouvrent la même porte. Chaque
  # secondaire ajoutée ici se confirme quand même depuis sa boîte : une faute de
  # frappe d'un admin ne doit pas donner l'accès à un inconnu.
  # La section « Adresses e-mail » du tiroir (`?geste=adresses`) ; la garde `garder_adresses` (admins du hub, jamais
  # une personne qui a un compte) a déjà parlé. Un ajout refusé (`add_email`) rend toujours cette page v1.
  def edit_emails
    redirige_vers_react(id: @enrollment.id) unless turbo_frame_request?
  end

  def add_email
    @new_email = add_member_email(@enrollment.member)
    render :edit_emails, status: :unprocessable_content unless performed?
  end

  def remove_email  = remove_member_email(@enrollment.member)
  def resend_email  = resend_member_email(@enrollment.member)
  def primary_email = make_member_email_primary(@enrollment.member)

  def update_registry
    attrs = params.require(:member_enrollment).permit(:address, :left_on, :leave_reason)
    MemberEnrollment.transaction do
      @enrollment.member.update!(address: attrs[:address].to_s.strip) if attrs.key?(:address)
      left_on = attrs[:left_on].presence
      @enrollment.update!(left_on: left_on, leave_reason: left_on ? attrs[:leave_reason] : nil)
    end
    return render_drawer_saved(@enrollment.reload, "administratio/members/show") if drawer_request?
    redirect_to params[:return_to].presence_in([ administratio_governance_path(structure_id: @enrollment.structure_id) ]) || administratio_members_path,
                notice: t("administratio.governance.registry_saved", name: @enrollment.member.name)
  rescue ActiveRecord::RecordInvalid
    render :edit_registry, status: :unprocessable_content
  end

  # Contacts du hub qui ne sont pas encore membres (email requis pour adhérer).
  def from_contacts
    # La promotion est une page de l'écran React (`/app/administratif/membres/promouvoir`) : la garde des gestes de
    # masse (admins du hub) a déjà parlé. Un refus d'envoi (`promote_contacts`) y revient avec son message.
    return if !turbo_frame_request? && redirige_vers_react

    @contacts = promotable_contacts.order(:organisation_name, :last_name, :first_name)
  end

  # Promotion Contact → membre adhérent, unitaire ou EN MASSE : adhésion + cotisation
  # offerte (0 €, jusqu'au 2026-12-31) + email de bienvenue si demandé.
  def promote_contacts
    contacts = promotable_contacts.where(id: Array(params[:contact_ids]))
    send_welcome = params[:send_welcome] == "1"

    promoted = 0
    contacts.each do |contact|
      # P6 — chemin unique de promotion (Contact#promote_to_member!), partagé avec Contacto.
      promoted += 1 if contact.promote_to_member!(send_welcome: send_welcome)
    end

    if promoted.zero?
      redirect_to from_contacts_administratio_members_path, alert: t("flash.administratio_members.none_promoted")
    else
      redirect_to administratio_members_path, notice: t("flash.administratio_members.promoted", count: promoted)
    end
  end

  # Compte utilisateur Terranova pour un membre : même mécanique que l'invitation
  # de Paramètres > Personnes (mot de passe aléatoire + lien de connexion par email).
  def create_user_account
    # Le geste vit au modèle (`MemberEnrollment#create_user_account!`, partagé avec
    # l'API) : nil quand le membre a déjà un compte, rien n'est alors touché.
    user = @enrollment.create_user_account!
    if user.nil?
      redirect_to administratio_members_path, alert: t("flash.administratio_members.already_user")
      return
    end
    # ISC-614 — période calme : le compte se crée quand même — seul l'email se
    # tait (dans le modèle), et le flash le dit.
    muet = user.quiet_email?
    redirect_to administratio_members_path,
                notice: t("flash.administratio_members.#{muet ? 'user_created_quiet' : 'user_created'}")
  end

  # P3 — « marquer la cotisation payée » : un virement est arrivé hors Stripe. La date
  # est saisie ; le passage `paid` (et l'email de confirmation) passe par le chemin
  # unique MembershipFee#mark_paid!, source `paid_manual`.
  def edit_fee
    @fee = @enrollment.next_pending_fee
    if @fee.nil?
      redirect_to administratio_members_path, alert: t("flash.administratio_members.no_pending_fee")
    elsif !turbo_frame_request?
      # Le geste « Marquer payée » du tiroir (`?geste=payer`), qui n'est offert qu'avec une cotisation à régler : la
      # même condition que cette page.
      redirige_vers_react(id: @enrollment.id)
    end
  end

  def mark_fee_paid
    fee = @enrollment.next_pending_fee
    if fee.nil?
      redirect_to administratio_members_path, alert: t("flash.administratio_members.no_pending_fee")
      return
    end
    paid_on = params.dig(:membership_fee, :paid_on).presence || Date.current.to_s
    fee.mark_paid!(on: Date.parse(paid_on).in_time_zone, source: "paid_manual")
    return render_drawer_saved(@enrollment.reload, "administratio/members/show") if drawer_request?
    redirect_to administratio_members_path, notice: t("flash.administratio_members.fee_marked_paid")
  end

  # Rappel de cotisation pour CE membre (retour Michael 2026-10-20 : « pour
  # certains en particulier, pas pour tous »). Chemin unique
  # MembershipFee#send_reminder!, partagé avec l'API.
  def send_fee_reminder
    fee = @enrollment.next_pending_fee
    if fee&.send_reminder!
      redirect_to members_return_path, notice: t("flash.administratio_members.reminder_sent", email: @enrollment.member.email)
    else
      redirect_to members_return_path, alert: t("flash.administratio_members.no_reminder")
    end
  end

  # P3 — campagne « demande de cotisation 2026 » : pour chaque membre du hub pas en
  # ordre jusqu'au 31 décembre, crée la cotisation `pending` (période jusqu'à fin
  # 2026) + le lien de paiement + l'email. Idempotente : relançable sans doublon
  # (la cotisation `pending` existante est le marqueur, comme au job quotidien).
  # La boucle vit dans `MembershipFeeCampaign#send!` (partagée avec l'API).
  def fee_campaign
    sent = MembershipFeeCampaign.new(current_hub).send!
    redirect_to administratio_members_path, notice: t("flash.administratio_members.campaign_sent", count: sent)
  end

  # #413 — conversion des adhésions OFFERTES, envoi n°1 : l'email de valeur (aucun
  # montant). Idempotent : chaque adhésion ne le reçoit qu'une fois.
  def conversion_value_emails
    sent = OfferedMembershipConversion.new(current_hub).send_value_emails!
    redirect_to administratio_members_path, notice: t("flash.administratio_members.conversion_value_sent", count: sent)
  end

  # #413 — envoi n°2 : l'invitation volontaire, à qui a reçu l'email de valeur
  # depuis au moins 7 jours. Ouvre la cotisation `pending` + le lien de paiement.
  def conversion_invitations
    sent = OfferedMembershipConversion.new(current_hub).send_invitations!
    redirect_to administratio_members_path, notice: t("flash.administratio_members.conversion_invitations_sent", count: sent)
  end

  private

  def member_emails_return_path = edit_emails_administratio_member_path(@enrollment)

  # Retour à la liste en gardant filtres et page (le rappel se fait souvent depuis
  # le filtre « À régler », membre après membre).
  def members_return_path
    administratio_members_path(params.permit(:membership_type, :fee_status, :structure_id, :page).to_h.compact_blank)
  end

  def set_enrollment
    @enrollment = current_hub.member_enrollments.find(params[:id])
  end

  def garder_gestes_de_masse
    redirect_to administratio_members_path, alert: t("flash.tenancy.admins_only") unless current_membership&.admin?
  end

  def garder_adresses
    cle = if !current_membership&.admin? then "admins_seulement"
    elsif @enrollment.member.adresses_gerees_par_la_personne? then "compte_gere_par_la_personne"
    end
    redirect_to administratio_members_path(piece: @enrollment.id), alert: t("adresses_secondaires.flash.#{cle}") if cle
  end

  def rangee_locals(enrollment) = { enrollment: enrollment, account: User.exists?(member_id: enrollment.member_id) }

  # Un contact est promouvable s'il a un email et que ce membre-là (par email→member
  # ou lien CRM) n'a pas déjà d'adhésion dans le hub — règle au modèle (partagée API).
  def promotable_contacts = Contact.promotable_to_membership(current_hub)

  def member_params
    params.require(:member).permit(:name, :email)
  end

  def enrollment_params
    params.require(:member_enrollment).permit(:membership_type, :joined_on)
  end
end

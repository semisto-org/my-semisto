# ISC-35 / ISC-206 — logique CRM contacts partagée par les deux surfaces
# (Adminland admin-gated, Contacto grant-gated). Une seule implémentation : les
# deux contrôleurs incluent ce concern. Les redirections se résolvent vers le bon
# namespace via les helpers `crm_*_path` (ContactsHelper, dérivés de Current.interface).
#
# Contact reste un Recordable : commentaires / @mentions / activité héritent de la
# spine (Recording#comment!). Strictement hub-scopé via `current_hub`.
module ContactsManageable
  extend ActiveSupport::Concern

  # #1179 — la liste blanche, la lecture des paramètres, la persistance des
  # associations et les organisations rattachables vivent DANS le concern partagé :
  # elles ne dépendent pas de la surface d'où part le geste. Contacto et Adminland
  # ne changent pas d'un caractère — les MÉTHODES leur arrivent quand même, parce
  # qu'`ActiveSupport::Concern` monte les dépendances d'un concern sur la classe
  # qui l'inclut.
  #
  # ⚠️ MAIS LES CONSTANTES, ELLES, ONT DÉMÉNAGÉ POUR DE BON. Le même mécanisme de
  # dépendance fait qu'`ContactAttributesWritable` n'est PAS dans les ancêtres de
  # ce module-ci (`append_features` l'enregistre en dépendance et rend `false`) :
  # `ContactsManageable::CONTACT_FIELDS` lève donc `NameError`. Vérifié, pas
  # supposé. Les nommer depuis l'extérieur se fait sur le concern qui les porte —
  # `ContactAttributesWritable::COORDINATE_FIELDS`, comme le fait désormais
  # `Participants::ContactsController`.
  include ContactAttributesWritable

  CONTACTS_PER_PAGE = 60

  # Tri par colonne du tableau (#264). Whitelist délibérément COURTE (reco Directeur
  # Design : « pas de tri pour le tri » — un CRM ne se parcourt ni par e-mail ni par
  # téléphone). Deux tris seulement : le Nom (personnes ET organisations d'une même
  # main) et la fraîcheur (Mise à jour). `maj` desc est le tri par DÉFAUT.
  CONTACT_SORTS = {
    "nom" => "LOWER(COALESCE(NULLIF(contacts.organisation_name, ''), contacts.last_name, contacts.first_name, contacts.email))",
    "maj" => "contacts.updated_at"
  }.freeze
  DEFAULT_CONTACT_SORT = "maj".freeze

  included do
    before_action :set_contact, only: %i[show edit update destroy comment impersonate portal_access]
  end

  # #254 + #264 — le tableur des contacts : recherche serveur (ILIKE), filtres (type,
  # étiquette, accès My Semisto), tri par colonne et pagination. Tous les paramètres se
  # combinent et l'URL reste partageable (GET). Préchargement anti-N+1 pour le tableau
  # (member pour l'accès portail, tags pour les étiquettes, orgs liées pour la colonne).
  def index
    scope = current_hub.contacts.includes({ member: :user }, :tags, :linked_organisations)
    @q = params[:q].to_s.strip
    scope = filter_contacts(scope, @q) if @q.present?
    # 2026-10-28 (Michael) — le switch Personnes / Organisations en tête de liste :
    # on regarde TOUJOURS l'une des deux familles, personnes par défaut.
    @kind = Contact::KINDS.include?(params[:type]) ? params[:type] : "person"
    # Une recherche ne perd jamais l'autre famille : on compte ce qu'elle y trouve.
    @other_kind_count = scope.where.not(kind: @kind).count if @q.present?
    scope = scope.where(kind: @kind)
    scope = scope.joins(:tags).where(tags: { id: params[:tag_id] }) if params[:tag_id].present?
    scope = filter_by_portal(scope, params[:portal]) if params[:portal].present? && @kind == "person"

    @tags = current_hub.tags.order(:name)
    @total_count = scope.count
    @pages = [ (@total_count.to_f / CONTACTS_PER_PAGE).ceil, 1 ].max
    @page  = params[:page].to_i.clamp(1, @pages)
    @contacts = scope.order(contacts_order_clause)
                     .limit(CONTACTS_PER_PAGE).offset((@page - 1) * CONTACTS_PER_PAGE).to_a
    @members_by_email = resolve_members_by_email(@contacts)
    # « Dernière visite » lit aussi le compte de l'app : préchargé, pas de N+1.
    ActiveRecord::Associations::Preloader.new(records: @members_by_email.values.compact, associations: :user).call
  end

  def new
    @contact = current_hub.contacts.new(kind: params[:kind].presence || "person")
  end

  def create
    @contact = current_hub.contacts.new(contact_params)
    if @contact.save
      sync_associations!(@contact)
      redirect_to helpers.crm_contact_path(@contact), notice: t("flash.contacts.created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def show
  end

  def edit
    @organisations = linkable_organisations
  end

  def update
    @contact.assign_attributes(contact_params)
    if @contact.save
      sync_associations!(@contact)
      redirect_to helpers.crm_contact_path(@contact), notice: t("flash.contacts.updated")
    else
      @organisations = linkable_organisations
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @contact.destroy
    redirect_to helpers.crm_contacts_path, notice: t("flash.contacts.deleted")
  end

  # ISC-35 — post a comment on the contact's Recording (reuses Recording#comment!).
  def comment
    recording = @contact.recording || @contact.send(:ensure_recording) || @contact.recording
    body = params.require(:comment).permit(:body)[:body]
    mentioned = MentionParser.new(hub: current_hub, text: body,
                                  audience: recording.bucket.mentionable_users).users - [ Current.user ]
    recording.comment!(creator: Current.user, body: body, mentioned: mentioned)
    redirect_to helpers.crm_contact_path(@contact), notice: t("flash.comments.added")
  end

  # ISC-210.3 — prise d'identité admin : ouvrir My Semisto au nom du contact. Réservé
  # aux ADMINS du hub. Émet un jeton d'impersonation (5 min, purpose dédié) pour le
  # member relié au contact et redirige vers le verify du portail (nouvel onglet côté
  # vue). Trace un Event (spine : Recording#record_event!) avec l'admin comme acteur.
  def impersonate
    return head :forbidden unless current_membership&.admin?

    member = @contact.member
    return head :unprocessable_content if @contact.email.blank? || member.nil?

    recording = @contact.recording || @contact.send(:ensure_recording) || @contact.recording
    recording&.record_event!(actor: Current.user, action: "my_semisto.impersonated",
                             details: { member_id: member.id, contact_id: @contact.id })

    token = MySemisto::Token.generate_impersonation_token(member)
    redirect_to MySemisto::Routing.verify_url(token: token), allow_other_host: true
  end

  # Epic #355 P6 (critère verrouillé, remplace le toggle P.0) — « donner l'accès
  # My Semisto » = PROMOUVOIR en membre adhérent (le gate est l'adhésion). Chemin
  # unique Contact#promote_to_member! (adhésion offerte + email de bienvenue).
  # Une seule direction : on ne « coupe » plus un accès ici — retirer une adhésion
  # est un geste d'administration, pas un switch. Admins du hub uniquement.
  def portal_access
    return head :forbidden unless current_membership&.admin?
    return head :unprocessable_content if @contact.email.blank?

    enrollment = @contact.promote_to_member!(send_welcome: true)

    if enrollment
      recording = @contact.recording || @contact.send(:ensure_recording) || @contact.recording
      recording&.record_event!(
        actor:   Current.user,
        action:  "my_semisto.portal_enabled", # libellé d'activité conservé : l'accès est bien ouvert
        details: { member_id: enrollment.member_id, contact_id: @contact.id }
      )
    end

    @portal_notice = enrollment ? t("flash.contacts.promoted_to_member") : t("flash.contacts.already_member")

    # Depuis le tableau : Turbo Stream qui remplace la cellule de la ligne. Depuis
    # la fiche (turbo désactivé) : redirection HTML classique avec flash (ISC-206).
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to helpers.crm_contact_path(@contact), notice: @portal_notice }
    end
  end

  private

  # Filtre « membre ASBL » (P6 — le gate My Semisto est l'adhésion). On raisonne
  # sur le Member EFFECTIF : celui relié (`member_id`) OU celui résolu par e-mail
  # (inscrits publics / import legacy — note coordination #312). `on` = membre
  # (par lien ou par e-mail) ; `off` = tout le reste. Sous-requêtes sur members
  # (portée globale) — jamais de fuite inter-hubs, le scope reste hub.
  def filter_by_portal(scope, value)
    enabled        = Member.where(id: MemberEnrollment.select(:member_id))
    enabled_ids    = enabled.select(:id).to_sql
    enabled_emails = enabled.select(:email).to_sql # members.email est normalisé (downcase)
    case value
    when "on"
      scope.where("contacts.member_id IN (#{enabled_ids}) OR LOWER(contacts.email) IN (#{enabled_emails})")
    when "off"
      scope.where(
        "(contacts.member_id IS NULL OR contacts.member_id NOT IN (#{enabled_ids})) " \
        "AND (contacts.email IS NULL OR LOWER(contacts.email) NOT IN (#{enabled_emails}))"
      )
    else scope
    end
  end

  # Résout par E-MAIL les Members des contacts dont `member_id` n'est pas (encore) posé
  # — cas courant des inscrits publics / import legacy : le Member existe (clé e-mail),
  # le lien CRM non. Un seul batch → l'état « Accès My Semisto » du tableau ne ment
  # jamais (jamais OFF affiché pour un accès réel). Voir note coordination #312.
  def resolve_members_by_email(contacts)
    emails = contacts.select { |c| c.member_id.nil? && c.email.present? }.map { |c| c.email.downcase }.uniq
    return {} if emails.empty?
    Member.index_by_any_email(emails) # 2026-10-21 — et les adresses secondaires
  end

  # Clause de tri du tableau (colonne cliquable). Sans paramètre, tri par DÉFAUT =
  # Mise à jour décroissante (fraîcheur). NULLS LAST pour ne pas remonter les vides.
  def contacts_order_clause
    if params[:sort].present? && CONTACT_SORTS.key?(params[:sort])
      dir = params[:dir] == "desc" ? "DESC" : "ASC"
      Arel.sql("#{CONTACT_SORTS[params[:sort]]} #{dir} NULLS LAST")
    else
      Arel.sql("#{CONTACT_SORTS[DEFAULT_CONTACT_SORT]} DESC NULLS LAST")
    end
  end

  # Recherche dans TOUS les champs texte du contact (2026-10-06) — la même que
  # l'annuaire d'Academy : deux recherches divergentes, ce seraient deux listes
  # différentes pour la même frappe.
  def filter_contacts(scope, query)
    scope.recherche_complete(query)
  end

  def set_contact
    @contact = current_hub.contacts.find(params[:id])
  end
end

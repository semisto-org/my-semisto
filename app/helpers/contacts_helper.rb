module ContactsHelper
  # Phase 6.1 — Contacto (lentille CRM grant-gated) et Adminland (admin-gated)
  # partagent UNE seule implémentation des contacts (vues + logique). Les liens se
  # résolvent vers le bon namespace selon le shell actif, dérivé de Current.interface
  # (« contacto » dans le shell Contacto, sinon Adminland). Aucune vue dupliquée.
  #
  # 2026-10-06 — Academy a son annuaire (contacts étiquetés « academy ») : la fiche,
  # l'édition et les commentaires y restent dans la lentille Academy.
  def contacts_ns
    case Current.interface.to_s
    when "contacto" then "contacto"
    when "academio" then "academio"
    else "adminland"
    end
  end

  # Academy édite et commente ; supprimer un contact reste un geste du CRM.
  def crm_can_destroy? = contacts_ns != "academio"

  # La fusion de contacts (#29) vit uniquement dans la lentille Contacto : ses
  # portes d'entrée (fiche, liste) ne s'affichent que dans ce shell.
  def contacto_lens? = Current.interface.to_s == "contacto"

  def crm_contacts_path(**opts) = send("#{contacts_ns}_contacts_path", **opts)
  def crm_contact_path(contact, **opts) = send("#{contacts_ns}_contact_path", contact, **opts)
  def new_crm_contact_path(**opts) = send("new_#{contacts_ns}_contact_path", **opts)
  def edit_crm_contact_path(contact, **opts) = send("edit_#{contacts_ns}_contact_path", contact, **opts)
  def comment_crm_contact_path(contact, **opts) = send("comment_#{contacts_ns}_contact_path", contact, **opts)
  # ISC-210.3 — prise d'identité My Semisto : portail admin, uniquement câblé côté Contacto.
  def impersonate_crm_contact_path(contact, **opts) = send("impersonate_#{contacts_ns}_contact_path", contact, **opts)
  # P.0 — toggle « Accès My Semisto » (opt-in), même contexte admin que l'impersonation.
  def portal_access_crm_contact_path(contact, **opts) = send("portal_access_#{contacts_ns}_contact_path", contact, **opts)

  # Epic #355 P6 — le contact est-il membre de l'ASBL ? (le gate My Semisto est
  # l'adhésion). Résolu depuis le Member EFFECTIF du contact (lien CRM ou email).
  def contact_asbl_member?(contact) = contact_effective_member(contact)&.asbl_member? || false

  # 2026-10-28 (Michael) — « quand s'est-il connecté à My Semisto pour la dernière
  # fois ». Deux traces, une seule réponse : la visite du portail (`Member#last_seen_at`,
  # membres sans compte d'app) et la présence dans l'app (`User#last_seen_at`). On
  # garde la plus récente. Aucune des deux n'est posée pendant une prise d'identité.
  def contact_last_seen_at(contact)
    member = contact_effective_member(contact)
    return nil unless member

    [ member.last_seen_at, member.user&.last_seen_at ].compact.max
  end

  # A-t-il un accès My Semisto ? Un compte d'app, ou une des portes du portail
  # (adhésion, porteur de projet design, stagiaire invité). Ne sert qu'à dire
  # « Jamais » plutôt que « — » à qui n'est jamais venu.
  def contact_my_semisto_access?(contact)
    member = contact_effective_member(contact)
    return false unless member

    member.user.present? || member.portal_reachable?
  end

  # Member effectif d'un contact : celui relié (`member_id`) OU, à défaut, celui
  # résolu par e-mail (inscrits publics / import legacy — le Member existe mais le
  # lien CRM n'est pas encore posé, note coordination #312). Le tableau précharge ces
  # résolutions dans `@members_by_email` (aucun N+1) ; hors tableau (fiche), on résout
  # à la volée pour ce seul contact (1 requête).
  def contact_effective_member(contact)
    return contact.member if contact.member
    return nil if contact.email.blank?

    key = contact.email.downcase
    if @members_by_email&.key?(key)
      @members_by_email[key]
    else
      Member.find_by_any_email(key)
    end
  end

  # Identité de lentille pour l'en-tête des vues contacts partagées : l'eyebrow suit
  # le shell actif (Contacto ou Adminland) pour ne jamais mentir sur le contexte.
  def crm_eyebrow = t("interface.#{{ "contacto" => "contacto", "academio" => "academio" }.fetch(contacts_ns, "administratio")}")

  # #264 — lien de tri d'en-tête de colonne (tableau). Whitelist volontairement
  # courte : Nom + Mise à jour (reco Directeur Design — « pas de tri pour le tri »).
  # Défaut implicite = Mise à jour desc → l'en-tête porte la flèche même sans
  # paramètre d'URL. Conserve les filtres, réinitialise la page, et navigue le frame
  # des résultats (turbo_action advance → URL partageable, historique correct).
  def contacts_sort_link(key, label)
    key = key.to_s
    active_sort = ContactsManageable::CONTACT_SORTS.key?(params[:sort]) ? params[:sort] : ContactsManageable::DEFAULT_CONTACT_SORT
    active_dir  = params[:sort].present? ? (params[:dir] == "desc" ? "desc" : "asc") : "desc"
    current  = active_sort == key
    next_dir = (current && active_dir == "asc") ? "desc" : "asc"
    arrow    = current ? (active_dir == "desc" ? "▾" : "▴") : ""
    query = request.query_parameters.symbolize_keys.merge(sort: key, dir: next_dir).except(:page)
    link_to crm_contacts_path(**query),
            class: "inline-flex items-center gap-1 transition hover:text-brand-700#{' text-brand-600' if current}",
            data: { turbo_frame: "contacts-results", turbo_action: "advance", testid: "contacts-sort-#{key}" } do
      safe_join([ label, tag.span(arrow, class: "text-brand-500") ])
    end
  end

  # Ligne secondaire de la cellule Contact : e-mail, à défaut téléphone (l'identité
  # porte son moyen de contact — pattern « people-list », reco Directeur Design).
  def contact_secondary_line(contact)
    contact.email.presence || contact.phone.presence
  end

  # Initiales d'un contact (personne ou organisation) pour la pastille d'avatar.
  def contact_initials(contact)
    parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
    (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
  end
end

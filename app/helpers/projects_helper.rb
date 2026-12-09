module ProjectsHelper
  # ── #1170 (ISC-1071) — A QUI DEMANDER L'ACCES ────────────────────────────────
  #
  # Le bandeau de lecture seule porte un geste et un seul : demander a entrer.
  # Encore faut-il savoir a qui. Il n'y a pas de role PAR PROJET dans Terranova
  # (« Roles = admin/membre par hub », CLAUDE.md) : l'interlocuteur naturel est
  # donc un ADMIN DU HUB qui est membre du projet — celui qui peut reellement
  # ouvrir la porte —, a defaut n'importe quel membre humain, a defaut le
  # createur. Nova ne compte jamais : elle est membre de CHAQUE projet
  # (`ensure_nova_membership`) et ecrire a un agent n'ouvre aucune porte.
  #
  # Nil quand personne ne reste : le lien n'est alors pas rendu du tout. Proposer
  # un geste qui ne mene nulle part est pire que ne rien proposer.
  def project_access_contact(project)
    humains = project.members.select { |u| u.respond_to?(:human?) ? u.human? : true }
    return project.creator if humains.empty?

    admins = Membership.where(hub_id: project.hub_id, role: "admin", user_id: humains.map(&:id)).pluck(:user_id).to_set
    humains.find { |u| admins.include?(u.id) } || humains.first
  end

  # Le `mailto:` de la demande d'acces. Arbitrage assume : l'issue laisse le
  # choix entre un Ping et un `mailto:`, et le composeur de Ping est un tiroir
  # sans destinataire pre-rempli — il n'y a pas de « mecanique simple » a
  # reutiliser. Un courriel pre-redige, lui, marche partout, y compris pour
  # quelqu'un qui lit la page sur son telephone.
  def project_access_request_mailto(project, destinataire)
    sujet = t("ui.projet_demande_acces_sujet", name: project.name)
    corps = t("ui.projet_demande_acces_corps", name: project.name)
    "mailto:#{destinataire.email_address}?subject=#{ERB::Util.url_encode(sujet)}&body=#{ERB::Util.url_encode(corps)}"
  end

  # ── ISC-1075 — L'ANNUAIRE ────────────────────────────────────────────────────
  #
  # Le badge d'etat d'une carte de l'annuaire, en UN mot. Quatre etats, dans cet
  # ordre de priorite : archive (le rangement prime, il explique la section
  # repliee ou la carte se trouve), membre (ce qui me concerne d'abord), ouvert a
  # tout le hub, et enfin la lecture seule — le cas par defaut depuis le
  # 2026-09-09.
  def project_directory_badge(project, member_ids)
    return [ t("ui.annuaire_badge_archive"), "bg-loam-100 text-loam-600" ] if project.status == "archived"
    return [ t("ui.annuaire_badge_membre"), "bg-brand-50 text-brand-700" ] if member_ids.include?(project.id)
    return [ t("ui.annuaire_badge_ouvert"), "bg-humus-50 text-humus-700" ] if project.access == "all_access"

    [ t("ui.annuaire_badge_lecture_seule"), "bg-amber-50 text-amber-700" ]
  end

  # Où mène l'onglet d'un outil : `[chemin, externe?]`. Un outil dont la racine
  # manque (installation incomplète) n'a pas d'onglet à ouvrir : `nil`.
  def tool_destination(tool)
    rr = tool.root_recording
    case tool.kind
    when "message_board"    then [ rr && message_board_path(rr), false ]
    when "todoset"          then [ rr && todoset_path(rr), false ]
    when "card_table"       then [ rr && card_table_path(rr), false ]
    when "vault"            then [ rr && vault_path(rr), false ]
    when "schedule"         then [ rr && schedule_path(rr), false ]
    when "campfire"         then [ rr && Messagerie::Liens.salon(rr), false ]
    when "questionnaire"    then [ rr && questionnaire_path(rr), false ]
    when "plan"             then [ rr && concept_path(rr), false ]
    when "reporting"        then [ project_reporting_path(tool.project), false ]
    when "palette"          then [ rr && palette_path(rr), false ]
    when "participant_list" then [ rr && participant_list_path(rr), false ]
    when "inbox"            then [ rr && inbox_path(rr), false ]
    when "retrospective"    then [ rr && retrospective_board_path(rr), false ]
    when "external_link", "designer_map" then [ tool.url, true ]
    end.then { |path, external| path.present? ? [ path, external ] : nil }
  end

  # Les onglets d'un projet, prêts pour `shared/_section_tabs` : « Activité »
  # (la page du projet) puis ses outils dans l'ordre réglé. `current` = l'outil
  # dont on regarde la page, `nil` sur la page du projet.
  def project_tabs(project, current: nil)
    onglets = [ { label: t("ui.projet_onglet_activite"), path: project_path(project),
                  current: current.nil?, testid: "project-tab-activity" } ]
    project.tab_tools(current_hub).includes(:root_recording, :project).each do |tool|
      path, external = tool_destination(tool)
      next unless path

      # La description d'un lien externe passe en infobulle de son onglet.
      onglets << { label: tool.display_name, path: path, external: external, title: tool.description,
                   current: current&.id == tool.id, testid: "project-tab-#{tool.id}", data: { tool_kind: tool.kind } }
    end
    onglets
  end
end

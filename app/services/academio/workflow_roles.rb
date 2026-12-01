module Academio
  # 2026-10-28 — QUI TIENT CHAQUE RÔLE du workflow (coordination, équipe de
  # formation, communication, administration).
  #
  # Le type d'activité donne la règle (`training_types.workflow_roles`), la
  # session peut la changer (`projects.workflow_roles`) : { "role" => user_id }.
  # Les animateur·rices sont des Contacts, pas des membres : sans membre désigné,
  # leurs tâches (photos du jour, matériel) vont à la coordination. Sans
  # coordination désignée, à qui a créé la session.
  module WorkflowRoles
    module_function

    # `session: false` : la règle du type seule (ce que « par défaut » veut dire
    # dans le formulaire de la session).
    def holder(project, role, session: true)
      role = role.presence || "coordination"
      id = (project.workflow_roles.to_h[role].presence if session) || project.training_type&.workflow_roles.to_h&.dig(role).presence
      user = id && project.hub.users.find_by(id: id)
      return user if user
      return holder(project, "coordination", session: session) unless role == "coordination"

      project.creator
    end

    # Le choix fait au niveau de la session, du type, ou nil (règle par défaut).
    def chosen_id(record, role) = record.workflow_roles.to_h[role].presence&.to_i

    # Nettoie un formulaire { role => id } : rôles connus, membres du hub.
    def sanitize(hub, params)
      member_ids = hub.users.pluck(:id).to_set
      WorkflowAction::ROLES.each_with_object({}) do |role, roles|
        id = params.to_h[role].to_s.strip
        roles[role] = id.to_i if id.present? && member_ids.include?(id.to_i)
      end
    end
  end
end

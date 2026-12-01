module Legacy
  # Phase 6.2b — table de correspondance des rôles fonctionnels de l'ancienne app
  # (`member_roles.role`) vers le nouvel univers : un **rôle de hub**
  # (`Membership.role` ∈ admin/member) et/ou un ou plusieurs **InterfaceGrant**
  # (`InterfaceGrant.interface`, hub-scopé).
  #
  # Consommée par Legacy::MemberImporter : pour chaque rôle legacy d'un membre,
  # l'importeur applique le `hub_role` (élévation de la Membership) et pose les
  # `grants` (accès constellation) sur l'utilisateur correspondant, dans chacun
  # des hubs où le membre est enrôlé.
  #
  # RÈGLE (mission 6.2b) : on ne mappe QUE les rôles à correspondance ÉVIDENTE.
  #
  # Rôles legacy OBSOLÈTES — intentionnellement NON MAPPÉS (décision Michael
  # 2026-07-03) : `shaper`, `comptable`, `coordination`, `communication`, `IT`,
  # `autre`. Ces rôles n'ont plus d'équivalent dans le nouvel univers ; ils sont
  # laissés hors de la table à dessein (ne PAS les réintroduire comme « à décider »).
  # Ils restent remontés tels quels dans le rapport de l'importeur ; jamais devinés.
  #
  # Interfaces cibles (InterfaceGrant::INTERFACES) :
  #   administratio · contacto · conceptio · academio · in_situ · planto(global)
  module MemberRoleMapping
    # Rôle legacy → { hub_role: "admin"|"member"|nil, grants: [interface, …] }.
    #
    #   admin     → rôle de hub `admin` SEULEMENT, AUCUN grant automatique
    #               (décision Michael 2026-07-03 : un `admin` legacy NE reçoit PAS
    #               d'accès finances/administratio d'office ; Michael attribue les
    #               grants lui-même).
    #   designer  → grant `conceptio`  (l'atelier de design de la constellation).
    #   formateur → grant `academio`   (l'espace formation/Academy).
    TABLE = {
      "admin"     => { hub_role: "admin", grants: [] },
      "designer"  => { hub_role: nil,     grants: %w[conceptio] },
      "formateur" => { hub_role: nil,     grants: %w[academio] }
    }.freeze

    # Univers complet des rôles fonctionnels de l'ancienne app (MemberRole::ROLES,
    # ~/code/terranova). Sert à distinguer « rôle connu mais non mappé (arbitrage) »
    # d'une « valeur de rôle inconnue » rencontrée à l'import.
    KNOWN_LEGACY_ROLES = %w[
      admin designer shaper formateur comptable coordination communication IT autre
    ].freeze

    module_function

    # La règle de mapping d'un rôle legacy, ou nil s'il n'est pas mappé.
    def for(role) = TABLE[role.to_s]

    def mapped?(role) = TABLE.key?(role.to_s)

    # Rôles legacy connus obsolètes, laissés volontairement hors de la table
    # (non mappés — décision Michael 2026-07-03).
    def unmapped_known_roles = KNOWN_LEGACY_ROLES - TABLE.keys
  end
end

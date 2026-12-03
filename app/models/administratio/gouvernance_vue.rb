# v2 : la GOUVERNANCE d'une structure en React (`/app/administratif/gouvernance`),
# telle que l'écran v1 `Administratio::GovernanceController#show` la compose :
# le conseil d'administration (mandats en fonction, puis terminés, avec ce qui
# demande un geste), l'approbation des comptes, le registre UBO et le registre
# des membres. Les registres légaux de l'ASBL se lisent tels qu'ils sont tenus :
# un mandat terminé garde sa trace, la confirmation UBO garde sa date.
#
# `FiscalYear.ensure_for` est appelé comme en v1 (il crée les exercices
# manquants de la structure avant de les lister).
class Administratio::GouvernanceVue
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub, :structure, :admin, :today

  def initialize(hub:, structure:, admin:, today: Date.current)
    @hub, @structure, @admin, @today = hub, structure, admin, today
  end

  # Un hub sans structure : rien à tenir encore, l'écran le dit.
  def self.sans_structure(admin:)
    { structure: nil, admin: admin, conseil: { en_fonction: [], termines: [] }, comptes: [], ubo: nil, registre: nil, options: nil }
  end

  def as_json(*)
    mandats = structure.board_mandates.includes(:appointed_by_assembly, :member).ordered.to_a
    en_fonction = mandats.select { |m| m.current?(today) }
    FiscalYear.ensure_for(structure)
    exercices = structure.fiscal_years.includes(:approved_by_assembly).recent_first.reject { |y| y.approval_stage(today) == :running }
    registre = MembersRegister.new(structure)
    {
      structure: { id: structure.id, nom: structure.name },
      admin: admin,
      conseil: {
        en_fonction: en_fonction.map { |m| mandat(m) },
        termines: (mandats - en_fonction).map { |m| mandat(m) }
      },
      comptes: exercices.map { |y| exercice(y) },
      ubo: ubo,
      registre: {
        effectifs: registre.current_rows.size,
        pdf: CHEMINS.registre_administratio_governance_path(structure_id: structure.id),
        sans_domicile: registre.missing_address.map do |row|
          { id: row.enrollment.id, nom: row.name,
            url: CHEMINS.edit_registry_administratio_member_path(row.enrollment, return_to: CHEMINS.administratio_governance_path(structure_id: structure.id)) }
        end
      },
      options: options
    }
  end

  def self.t(cle, **args) = I18n.t("administratio.governance.#{cle}", **args)
  def t(...) = self.class.t(...)

  def mandat(m)
    {
      id: m.id,
      full_name: m.full_name,
      role: { cle: m.role, libelle: t("roles.#{m.role}") },
      member_id: (m.member_id if admin),
      starts_on: m.starts_on.iso8601,
      ends_on: m.ends_on&.iso8601,
      ended_on: m.ended_on&.iso8601,
      published_on: m.published_on&.iso8601,
      appointed_by_assembly_id: m.appointed_by_assembly_id,
      nomme_par: m.appointed_by_assembly && t(:appointed_by, date: I18n.l(m.appointed_by_assembly.held_on)),
      notes: (m.notes if admin),
      alertes: m.alerts(today).map { |a| { cle: a.to_s, libelle: t("alerts.#{a}") } }
    }
  end

  def exercice(y)
    stage = y.approval_stage(today)
    texte = I18n.t("administratio.fiscal_years.approval_stage.#{stage}",
                   due: I18n.l(y.approval_due_on, format: :long),
                   filing_due: (I18n.l(y.filing_due_on, format: :long) if y.filing_due_on),
                   assembly: (I18n.l(y.approved_by_assembly.held_on, format: :long) if y.approved_by_assembly),
                   filed: (I18n.l(y.filed_on, format: :long) if y.filed_on))
    { id: y.id, titre: I18n.t("administratio.fiscal_years.year_title", label: y.label), etape: stage.to_s, texte: texte,
      en_retard: y.approval_late?(today), url: CHEMINS.administratio_fiscal_year_path(y, anchor: "approbation") }
  end

  def ubo
    statut = structure.ubo_status(today)
    {
      statut: statut.to_s,
      texte: t("ubo.#{statut}", date: (I18n.l(structure.ubo_confirmed_on, format: :long) if structure.ubo_confirmed_on),
                                due: (I18n.l(structure.ubo_due_on, format: :long) if structure.ubo_due_on)),
      confirme_le: structure.ubo_confirmed_on&.iso8601,
      echeance: structure.ubo_due_on&.iso8601
    }
  end

  # Les listes du formulaire de mandat (v1 `load_choices`) : seulement pour qui
  # peut écrire.
  def options
    return nil unless admin
    {
      roles: BoardMandate::ROLES.map { |r| { cle: r, libelle: t("roles.#{r}") } },
      structures: hub.structures.ordered.map { |s| { cle: s.id.to_s, libelle: s.name } },
      membres: Member.joins(:member_enrollments).where(member_enrollments: { hub_id: hub.id }).distinct.order(:name)
                     .map { |m| { cle: m.id.to_s, libelle: m.name.presence || m.email } },
      assemblees: hub.general_assemblies.where(structure_id: structure.id).reverse_chronological
                     .map { |a| { cle: a.id.to_s, libelle: a.display_title || t(:assembly_of, date: I18n.l(a.held_on)) } }
    }
  end
end

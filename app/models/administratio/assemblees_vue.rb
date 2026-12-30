# v2 : les ASSEMBLÉES GÉNÉRALES du hub en React (`/app/administration/assemblies`),
# telles que l'écran v1 `Administratio::GeneralAssembliesController#index` les
# compose : la prochaine AG mise en avant (de la structure choisie, sinon du
# hub), puis toutes les autres de la plus récente à la plus ancienne, chacune
# avec ses documents. Une AG qui a approuvé des comptes ne se supprime pas :
# la ligne le dit. Lecture pure.
class Administratio::AssembleesVue
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub, :structure, :today

  def initialize(hub:, structure:, today: Date.current)
    @hub, @structure, @today = hub, structure, today
  end

  def as_json(*)
    prochaine = GeneralAssembly.next_for(hub, on: today, structure: structure)
    portee = hub.general_assemblies.reverse_chronological.includes(:structure, :approved_fiscal_years, documents_attachments: :blob)
    portee = portee.where(structure_id: structure.id) if structure
    structures = hub.structures.ordered.map { |s| { id: s.id, nom: s.name } }
    {
      prochaine: prochaine && ligne(portee.find { |a| a.id == prochaine.id } || prochaine).merge(jours: (prochaine.held_on - today).to_i),
      lignes: portee.reject { |a| a.id == prochaine&.id }.map { |a| ligne(a) },
      aucune: !hub.general_assemblies.exists?,
      # Le formulaire ne propose la structure que si le hub en tient plusieurs.
      structures: structures,
      structure_defaut: Structure.default_for(hub)&.id
    }
  end

  def ligne(a)
    approuves = a.approved_fiscal_years.map(&:label)
    {
      id: a.id,
      held_on: a.held_on.iso8601,
      title: a.title,
      notes: a.notes,
      structure: a.structure && { id: a.structure.id, nom: a.structure.name },
      documents: a.documents.map { |d| { id: d.id, nom: d.filename.to_s, url: CHEMINS.rails_blob_path(d, disposition: "attachment", only_path: true) } },
      # v1 `keep_if_it_approved_accounts` : l'approbation des comptes y renvoie.
      suppression: (a.errors.generate_message(:base, :assembly_approved_accounts, labels: approuves.to_sentence) if approuves.any?)
    }
  end
end

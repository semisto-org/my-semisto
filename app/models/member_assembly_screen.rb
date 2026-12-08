# v2 : la fiche d'une Assemblée Générale côté membre, ce que rend l'écran My
# Semisto `MySemisto::AssembliesController#show` : date, titre, ordre du jour
# (notes) et documents (convocation, PV, comptes) à télécharger.
#
# Même règle d'accès que la v1 : on ne voit une AG que si l'on est (ou a été)
# effectif d'un hub à la date où elle s'est tenue. Sinon `find` rend nil et
# l'API répond 404, sans dire si l'AG existe.
class MemberAssemblyScreen
  DATE = "%-d %B %Y".freeze

  def self.find(member, id)
    member.member_enrollments.associatives.includes(:hub, :membership_type_changes).each do |enrollment|
      assembly = enrollment.hub.general_assemblies.with_attached_documents.find_by(id: id)
      return new(assembly) if assembly && enrollment.effectif_on?(assembly.held_on)
    end
    nil
  end

  def initialize(assembly)
    @assembly = assembly
  end

  def as_json(*)
    {
      id: @assembly.id,
      date: I18n.l(@assembly.held_on, format: DATE),
      held_on: @assembly.held_on.iso8601,
      upcoming: @assembly.upcoming?,
      title: @assembly.display_title,
      notes: @assembly.notes.presence,
      documents: @assembly.documents.map { document_json(_1) }
    }
  end

  private

  def document_json(attachment)
    {
      id: attachment.id,
      filename: attachment.filename.to_s,
      content_type: attachment.content_type,
      byte_size: attachment.byte_size,
      download_url: Rails.application.routes.url_helpers.rails_blob_path(attachment, disposition: "attachment", only_path: true)
    }
  end
end

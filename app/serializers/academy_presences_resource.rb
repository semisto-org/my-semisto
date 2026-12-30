# v2 : la matrice des présences d'une session (`GET
# /api/v1/my/academy/sessions/:id/attendance`), lue par `Academio::PagePresences`
# comme la v1 `participant_lists/attendances#show` : une ligne par inscription
# active (par date d'inscription), une colonne par séance datée non annulée,
# une case à trois états (present, absent, unmarked).
class AcademyPresencesResource
  include Alba::Resource

  root_key :academy_presences

  attribute(:session) { |page| AcademyPresencesSupport.session(page, params[:lecture]) }
  attribute(:entete) { |page| AcademyPresencesSupport.entete(page, params[:lecture]) }
  attribute(:seances) { |page| page.seances.map { |rec| AcademyPresencesSupport.seance(page, rec) } }

  attribute :participants do |page|
    page.inscriptions.map do |rec|
      {
        id: rec.id,
        nom: rec.recordable.contact.display_name,
        cases: page.seances.map { |class_session| page.etat(class_session, rec) }
      }
    end
  end
end

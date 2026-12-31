# v2 : la matrice des présences d'une session (`GET
# /api/v1/my/academy/sessions/:id/attendance`), lue par `Academio::AttendancePage`
# comme la v1 `participant_lists/attendances#show` : une ligne par inscription
# active (par date d'inscription), une colonne par séance datée non annulée,
# une case à trois états (present, absent, unmarked).
class AcademyAttendancesResource
  include Alba::Resource

  root_key :academy_attendances

  attribute(:session) { |page| AcademyAttendancesSupport.session(page, params[:reading]) }
  attribute(:header) { |page| AcademyAttendancesSupport.header(page, params[:reading]) }
  attribute(:class_sessions) { |page| page.class_sessions.map { |rec| AcademyAttendancesSupport.class_session(page, rec) } }

  attribute :participants do |page|
    page.registrations.map do |rec|
      {
        id: rec.id,
        name: rec.recordable.contact.display_name,
        checkboxes: page.class_sessions.map { |class_session| page.state(class_session, rec) }
      }
    end
  end
end

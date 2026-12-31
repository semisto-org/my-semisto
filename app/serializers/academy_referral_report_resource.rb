# v2 : l'onglet Reporting › Canaux de l'Academy (`GET /api/v1/my/academy/reporting/channels`).
class AcademyReferralReportResource
  include Alba::Resource

  root_key :academy_channels

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs(:reporting) }
  attribute(:question) { |_| ReferralChannel.question }
  attributes :asked, :answered, :unanswered, :channels, :others
end

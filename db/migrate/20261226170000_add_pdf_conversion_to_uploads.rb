# Where the conversion of a Word file into a PDF stands (UploadPdfConversionJob).
class AddPdfConversionToUploads < ActiveRecord::Migration[8.1]
  def change
    add_column :uploads, :pdf_conversion_requested_at, :datetime
    add_column :uploads, :pdf_conversion_failed_at, :datetime
  end
end

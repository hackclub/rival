# A project's picture is its screenshot now. Only the attachment's name changes:
# the files and their resized copies stay as they are.
class RenameCoverImageToScreenshot < ActiveRecord::Migration[8.1]
  def up = rename_attachments("cover_image", "screenshot")
  def down = rename_attachments("screenshot", "cover_image")

  private

  def rename_attachments(from, to)
    execute <<~SQL
      UPDATE active_storage_attachments SET name = #{quote(to)}
      WHERE record_type = 'Project' AND name = #{quote(from)}
    SQL
  end
end

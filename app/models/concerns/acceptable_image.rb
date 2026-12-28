# Image uploads (project screenshots, shop items): PNG, JPEG or WEBP up to 10 MB.
# The type comes from the file's own bytes, never its name or the type the
# browser claimed, so renaming a file to .png doesn't get it through.
module AcceptableImage
  extend ActiveSupport::Concern

  CONTENT_TYPES = %w[ image/png image/jpeg image/webp ].freeze
  MAX_SIZE = 10.megabytes

  class_methods do
    def validates_image(name)
      validate { check_image(name) if public_send(name).attached? }
    end
  end

  private

  def check_image(name)
    blob = public_send(name).blob
    if (sniffed = sniffed_content_type(name))
      blob.content_type = sniffed
    end

    errors.add(name, "must be a PNG, JPEG or WEBP image") unless blob.content_type.in?(CONTENT_TYPES)
    if blob.byte_size > MAX_SIZE
      errors.add(name, "must be #{ActiveSupport::NumberHelper.number_to_human_size(MAX_SIZE)} or smaller")
    end
  end

  # For a newly uploaded file: its type judged by magic bytes alone.
  def sniffed_content_type(name)
    attachable = attachment_changes[name.to_s]&.attachable
    io = attachable.is_a?(Hash) ? attachable[:io] : attachable.try(:to_io)
    return unless io

    Marcel::MimeType.for(io).tap { io.rewind }
  end
end

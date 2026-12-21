module Bottles
  # Decode the upload before accepting it. Only a metadata-free, upright
  # rendition goes into storage. Do not store the original phone photo.
  class PhotoUpload
    class Invalid < StandardError; end

    def self.build(bottle:, user:, file:, consent:)
      unless consent == "1"
        raise Invalid, "Confirm that you took the photo and give permission to publish it."
      end
      bottle.bottle_photos.build(user: user, submitted_name: bottle.name, consented_at: Time.current, image: prepare(file))
    end

    def self.prepare(file)
      require "vips"
      unless file.is_a?(ActionDispatch::Http::UploadedFile) && file.size.between?(1, Review::MAX_IMAGE_SIZE)
        raise Invalid, "Choose a JPEG, PNG or WebP up to 15 MB."
      end

      path = file.tempfile.path
      unless %w[image/jpeg image/png image/webp].include?(Marcel::MimeType.for(file.tempfile))
        raise Invalid, "Use a JPEG, PNG or WebP photo."
      end
      photo = Vips::Image.new_from_file(path, access: :sequential, fail_on: :error)
      unless %w[jpegload pngload webpload].include?(photo.get("vips-loader"))
        raise Invalid, "Use a JPEG, PNG or WebP photo."
      end

      raise Invalid, "Choose a photo under 60 megapixels." if photo.width * photo.height > 60_000_000
      photo = photo.autorot
      if photo.width < 600 || photo.height < 800
        raise Invalid, "Use a larger photo, at least 600 pixels wide and 800 pixels tall."
      end

      photo = photo.thumbnail_image(1600, height: 2000, size: :down)
      data = photo.webpsave_buffer(Q: 90, strip: true)
      { io: StringIO.new(data), filename: "bottle.webp", content_type: "image/webp" }
    rescue Vips::Error
      raise Invalid, "We couldn’t read this photo. Choose a JPEG, PNG or WebP."
    end
  end
end

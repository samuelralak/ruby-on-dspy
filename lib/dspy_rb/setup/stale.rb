# frozen_string_literal: true

require "fileutils"
require "find"

module DSPyRb
  module Setup
    # Environments whose gem folder is gone, which setup removes; the app never does.
    module Stale
      class << self
        def remove(root, built:, out:)
          found(root, built).each do |folder, named|
            megabytes = freed(folder) / 1_000_000

            FileUtils.rm_r(folder)
            Dir.rmdir(File.dirname(folder)) if Dir.empty?(File.dirname(folder))
            out.puts("dspy-rb setup: removed #{folder}, whose gem folder #{named} is gone, freeing #{megabytes} MB")
          # Another setup removed it first.
          rescue Errno::ENOENT
            next
          end
        end

        private

        # The old layout keeps its venv right in the version folder.
        def found(root, built)
          Dir.glob(File.join(root, "*", "*")).filter_map do |folder|
            venv = File.basename(folder) == "venv" ? folder : File.join(folder, "venv")
            named = venv != built && removable?(folder) && gem_folder(venv)

            [folder, named] if named && !File.exist?(named)
          end
        end

        # A version folder's own, so never the shared CPython or uv; a symlink may lead out of the root.
        def removable?(folder)
          parent = File.dirname(folder)

          Gem::Version.correct?(File.basename(parent)) && [folder, parent].none? { File.symlink?(_1) }
        end

        # None, or empty, while a setup is still building the environment.
        def gem_folder(venv)
          pth = Dir.glob(File.join(venv, "lib", "python*", "site-packages", "dspy_rb.pth")).first
          named = pth && File.read(pth).chomp

          named if named && File.absolute_path?(named)
        end

        # Only a file's last link frees space; on Linux uv hard-links its cache in (`uv help sync`).
        def freed(folder)
          Find.find(folder).map { File.lstat(_1) }.select { _1.file? && _1.nlink == 1 }.sum(&:size)
        end
      end
    end
  end
end

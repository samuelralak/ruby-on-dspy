# frozen_string_literal: true

require "fileutils"
require "find"

module DSPyRb
  module Setup
    # Environments whose gem copy is gone, which setup removes; the app never does.
    module Stale
      # The one line setup writes: an absolute folder, with no NUL and no second line.
      NAMED = %r{\A/[^\0\n]*\z}

      # A removed Ruby or app takes that folder with it, but so does an unmounted volume.
      HOLDER_GONE = "the folder that held its gem is gone; delete it if that Ruby or app is gone for good"

      class << self
        def remove(root, built:, out:)
          Dir.glob("*/*", base: root).each do |path|
            folder = File.join(root, path)

            # The old layout keeps its venv right in the version folder.
            venv = path.end_with?("/venv") ? folder : File.join(folder, "venv")

            sweep(folder, venv, out) if venv != built && removable?(folder)
          # Another setup removed it first, or is building beside it.
          rescue Errno::ENOENT, Errno::ENOTEMPTY
            next
          rescue SystemCallError => e
            kept(out, folder, SystemCallError.new(nil, e.errno).message)
          end
        end

        private

        def sweep(folder, venv, out)
          named = served(venv)

          return unless named
          return kept(out, folder, "its dspy_rb.pth names no absolute folder") unless named.match?(NAMED)
          return unless gone?(named)
          return kept(out, folder, HOLDER_GONE) unless held?(named)

          megabytes = megabytes(folder)

          # Checked again, as a setup may have put the gem copy back meanwhile.
          return unless served(venv) == named && stale?(named)

          FileUtils.rm_r(folder)
          out.puts("ruby-on-dspy setup: removed #{folder} (#{megabytes} MB of files)")
          tidy(File.dirname(folder))
        end

        # Left as it is when another setup builds in it meanwhile, or it cannot be removed.
        def tidy(version)
          Dir.rmdir(version) if Dir.empty?(version)
        rescue SystemCallError
          nil
        end

        def kept(out, folder, reason)
          out.puts("ruby-on-dspy setup: kept #{folder}: #{reason}")
        end

        # A version folder's own, so never the shared CPython or uv; a symlink may lead out of the root.
        def removable?(folder)
          parent = File.dirname(folder)

          Gem::Version.correct?(File.basename(parent)) && [folder, parent].none? { File.symlink?(_1) }
        end

        # None while a setup is still building the environment.
        def served(venv)
          pth = Dir.glob("lib/python*/site-packages/dspy_rb.pth", base: venv).first

          File.binread(File.join(venv, pth)).chomp if pth
        end

        # Only "no such file" is gone; any other error keeps the environment.
        def gone?(named)
          File.stat(named)
          false
        rescue Errno::ENOENT
          true
        end

        # The folder that held the gem copy, as `named` is the copy's python folder.
        def held?(named)
          File.directory?(File.dirname(named, 2))
        end

        def stale?(named)
          gone?(named) && held?(named)
        end

        # The files' total; uv links or clones them from its cache, so less may come free (`uv help sync`).
        def megabytes(folder)
          Find.find(folder).map { File.lstat(_1) }.select(&:file?).sum(&:size) / 1_000_000
        end
      end
    end
  end
end

import '../domain/photo_keeping.dart';
import 'image_store.dart';
import 'submission_models.dart';
import 'submission_repository.dart';

/// Deletes photos of sent assignments once they're older than the
/// student's choice, or when the student deletes them by hand (spec
/// §8.1). Never touches assignments that aren't sent: their photos are
/// needed to send them.
class PhotoCleanup {
  PhotoCleanup(this._repo, this._images);

  final SubmissionRepository _repo;
  final ImageStore _images;

  /// Sent assignments whose photos [keeping] says should go now.
  Future<List<Submission>> due(PhotoKeeping keeping, {DateTime? now}) async {
    final cutoff = keeping.cutoff(now ?? DateTime.now());
    return cutoff == null ? const [] : _repo.photosDueBefore(cutoff);
  }

  /// Deletes the photos that are due. Returns how many assignments lost
  /// their photos.
  Future<int> run(PhotoKeeping keeping, {DateTime? now}) async {
    var deleted = 0;
    for (final s in await due(keeping, now: now)) {
      if (await deletePhotos(s.id)) deleted++;
    }
    return deleted;
  }

  /// Deletes one sent assignment's photos, keeping its history. Returns
  /// false if it isn't sent, is being sent again, or has no photos.
  Future<bool> deletePhotos(int submissionId) async {
    // Recorded first, guarded by status, so a send can't start using
    // photos that are about to go.
    if (!await _repo.markPhotosDeleted(submissionId)) return false;
    await _images.deleteSubmissionImages(submissionId);
    return true;
  }

  /// Deletes the photos of every sent assignment.
  Future<int> deleteAllSent() async {
    var deleted = 0;
    for (final s in await _repo.sentWithPhotos()) {
      if (await deletePhotos(s.id)) deleted++;
    }
    return deleted;
  }
}

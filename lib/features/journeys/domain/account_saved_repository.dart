import 'local_workspace.dart';

abstract interface class AccountSavedRepository {
  Future<List<SavedItem>> list();
  Future<void> setSaved(SavedItem item, bool saved);
}

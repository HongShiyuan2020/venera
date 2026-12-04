import 'package:venera/foundation/comic_type.dart';

const int kWirelessSyncProtocolVersion = 1;

enum FavoritesSyncMode {
  mergeTwoWay('mergeTwoWay'),
  pullMerge('pullMerge'),
  pushMerge('pushMerge'),
  pullOverwrite('pullOverwrite');

  const FavoritesSyncMode(this.wireValue);

  final String wireValue;

  static FavoritesSyncMode fromWireValue(String? value) {
    return FavoritesSyncMode.values.firstWhere(
      (mode) => mode.wireValue == value,
      orElse: () => FavoritesSyncMode.mergeTwoWay,
    );
  }
}

class FavoritesSyncComic {
  final String id;
  final String name;
  final String author;
  final int type;
  final String? sourceKey;
  final List<String> tags;
  final String coverPath;
  final String time;
  final int displayOrder;

  const FavoritesSyncComic({
    required this.id,
    required this.name,
    required this.author,
    required this.type,
    this.sourceKey,
    required this.tags,
    required this.coverPath,
    required this.time,
    required this.displayOrder,
  });

  /// Resolves the effective [ComicType] value on the receiving device.
  /// Prefers [sourceKey] when known (to protect against hash differences),
  /// falling back to the raw integer [type].
  int resolveTypeValue() {
    if (sourceKey == 'local') {
      return ComicType.local.value;
    }
    if (sourceKey != null &&
        sourceKey!.isNotEmpty &&
        !sourceKey!.startsWith('Unknown:')) {
      return ComicType.fromKey(sourceKey!).value;
    }
    return type;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'author': author,
        'type': type,
        if (sourceKey != null) 'sourceKey': sourceKey,
        'tags': tags,
        'coverPath': coverPath,
        'time': time,
        'displayOrder': displayOrder,
      };

  static FavoritesSyncComic fromJson(Map<String, dynamic> json) {
    final rawId = json['id'] ?? json['target'];
    if (rawId is! String || rawId.isEmpty) {
      throw const FormatException('Invalid comic id');
    }
    final rawType = json['type'];
    if (rawType is! int) {
      throw const FormatException('Invalid comic type');
    }
    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    final rawTime = json['time'];
    final fallbackTime = DateTime.now()
        .toIso8601String()
        .replaceFirst('T', ' ')
        .substring(0, 19);

    return FavoritesSyncComic(
      id: rawId,
      name: (json['name'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      type: rawType,
      sourceKey: json['sourceKey'] is String ? json['sourceKey'] as String : null,
      tags: tags,
      coverPath: (json['coverPath'] ?? '').toString(),
      time: (rawTime is String && rawTime.isNotEmpty) ? rawTime : fallbackTime,
      displayOrder: json['displayOrder'] is int ? json['displayOrder'] as int : 0,
    );
  }
}

class FavoritesSyncFolder {
  final String name;
  final List<FavoritesSyncComic> comics;
  final String? linkedSourceKey;
  final String? linkedSourceFolder;

  const FavoritesSyncFolder({
    required this.name,
    required this.comics,
    this.linkedSourceKey,
    this.linkedSourceFolder,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'comics': comics.map((e) => e.toJson()).toList(),
        if (linkedSourceKey != null) 'linkedSourceKey': linkedSourceKey,
        if (linkedSourceFolder != null) 'linkedSourceFolder': linkedSourceFolder,
      };

  static FavoritesSyncFolder fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    if (name is! String || !isValidSyncFolderName(name)) {
      throw FormatException('Invalid folder name: $name');
    }
    final rawComics = json['comics'];
    if (rawComics is! List) {
      throw FormatException('Invalid comics list for folder $name');
    }
    final comics = <FavoritesSyncComic>[];
    for (var i = 0; i < rawComics.length; i++) {
      final item = rawComics[i];
      if (item is Map<String, dynamic>) {
        final parsed = FavoritesSyncComic.fromJson(item);
        comics.add(parsed);
      } else if (item is Map) {
        comics.add(
          FavoritesSyncComic.fromJson(Map<String, dynamic>.from(item)),
        );
      }
    }
    return FavoritesSyncFolder(
      name: name,
      comics: comics,
      linkedSourceKey: json['linkedSourceKey'] is String
          ? json['linkedSourceKey'] as String
          : null,
      linkedSourceFolder: json['linkedSourceFolder'] is String
          ? json['linkedSourceFolder'] as String
          : null,
    );
  }
}

class FavoritesSyncSnapshot {
  final int protocolVersion;
  final String deviceId;
  final String deviceName;
  final String exportedAt;
  final List<String> folderOrder;
  final List<FavoritesSyncFolder> folders;

  const FavoritesSyncSnapshot({
    this.protocolVersion = kWirelessSyncProtocolVersion,
    required this.deviceId,
    required this.deviceName,
    required this.exportedAt,
    required this.folderOrder,
    required this.folders,
  });

  int get totalComics =>
      folders.fold<int>(0, (sum, f) => sum + f.comics.length);

  Map<String, dynamic> toJson() => {
        'info': 'Generated by Venera Wireless Sync',
        'protocolVersion': protocolVersion,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'exportedAt': exportedAt,
        'folderOrder': folderOrder,
        'folders': folders.map((e) => e.toJson()).toList(),
      };

  static FavoritesSyncSnapshot fromJson(Map<String, dynamic> json) {
    // Also support single-folder Venera JSON format (exported via folderToJson)
    if (json['folders'] == null &&
        json['name'] is String &&
        json['comics'] is List) {
      final folder = FavoritesSyncFolder.fromJson(json);
      return FavoritesSyncSnapshot(
        protocolVersion: kWirelessSyncProtocolVersion,
        deviceId: (json['deviceId'] ?? 'web-import').toString(),
        deviceName: (json['deviceName'] ?? 'JSON Import').toString(),
        exportedAt: (json['exportedAt'] ?? DateTime.now().toIso8601String())
            .toString(),
        folderOrder: [folder.name],
        folders: [folder],
      );
    }

    final rawFolders = json['folders'];
    if (rawFolders is! List) {
      throw const FormatException('Missing folders list in sync snapshot');
    }
    final folders = <FavoritesSyncFolder>[];
    for (final entry in rawFolders) {
      if (entry is Map<String, dynamic>) {
        folders.add(FavoritesSyncFolder.fromJson(entry));
      } else if (entry is Map) {
        folders.add(
          FavoritesSyncFolder.fromJson(Map<String, dynamic>.from(entry)),
        );
      }
    }
    final rawOrder = json['folderOrder'];
    final folderOrder = rawOrder is List
        ? rawOrder
            .map((e) => e.toString())
            .where(isValidSyncFolderName)
            .toList()
        : folders.map((e) => e.name).toList();

    return FavoritesSyncSnapshot(
      protocolVersion: json['protocolVersion'] is int
          ? json['protocolVersion'] as int
          : kWirelessSyncProtocolVersion,
      deviceId: (json['deviceId'] ?? '').toString(),
      deviceName: (json['deviceName'] ?? 'Unknown Device').toString(),
      exportedAt: (json['exportedAt'] ?? DateTime.now().toIso8601String())
          .toString(),
      folderOrder: folderOrder,
      folders: folders,
    );
  }
}

class FavoritesSyncMergeResult {
  final int foldersCreated;
  final int foldersUpdated;
  final int comicsAdded;
  final int comicsUpdated;
  final int comicsRemoved;
  final int comicsUnchanged;
  final int localTypeComics;

  const FavoritesSyncMergeResult({
    this.foldersCreated = 0,
    this.foldersUpdated = 0,
    this.comicsAdded = 0,
    this.comicsUpdated = 0,
    this.comicsRemoved = 0,
    this.comicsUnchanged = 0,
    this.localTypeComics = 0,
  });

  bool get hasChanges =>
      foldersCreated > 0 ||
      comicsAdded > 0 ||
      comicsUpdated > 0 ||
      comicsRemoved > 0;

  Map<String, dynamic> toJson() => {
        'foldersCreated': foldersCreated,
        'foldersUpdated': foldersUpdated,
        'comicsAdded': comicsAdded,
        'comicsUpdated': comicsUpdated,
        'comicsRemoved': comicsRemoved,
        'comicsUnchanged': comicsUnchanged,
        'localTypeComics': localTypeComics,
      };

  static FavoritesSyncMergeResult fromJson(Map<String, dynamic> json) {
    return FavoritesSyncMergeResult(
      foldersCreated: (json['foldersCreated'] as num?)?.toInt() ?? 0,
      foldersUpdated: (json['foldersUpdated'] as num?)?.toInt() ?? 0,
      comicsAdded: (json['comicsAdded'] as num?)?.toInt() ?? 0,
      comicsUpdated: (json['comicsUpdated'] as num?)?.toInt() ?? 0,
      comicsRemoved: (json['comicsRemoved'] as num?)?.toInt() ?? 0,
      comicsUnchanged: (json['comicsUnchanged'] as num?)?.toInt() ?? 0,
      localTypeComics: (json['localTypeComics'] as num?)?.toInt() ?? 0,
    );
  }
}

class FavoritesFolderBrief {
  final String name;
  final int count;
  final String? linkedSourceKey;

  const FavoritesFolderBrief({
    required this.name,
    required this.count,
    this.linkedSourceKey,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'count': count,
        if (linkedSourceKey != null) 'linkedSourceKey': linkedSourceKey,
      };

  static FavoritesFolderBrief fromJson(Map<String, dynamic> json) {
    return FavoritesFolderBrief(
      name: (json['name'] ?? '').toString(),
      count: (json['count'] as num?)?.toInt() ?? 0,
      linkedSourceKey: json['linkedSourceKey'] is String
          ? json['linkedSourceKey'] as String
          : null,
    );
  }
}

bool isValidSyncFolderName(String name) {
  if (name.isEmpty || name.length > 100) return false;
  if (name.contains('"')) return false;
  if (name == 'folder_order' || name == 'folder_sync') return false;
  if (name.toLowerCase().startsWith('sqlite_')) return false;
  return true;
}

abstract interface class FavoritesSyncStore {
  List<FavoritesFolderBrief> listFolders();

  int get totalUniqueComics;

  FavoritesSyncSnapshot exportSnapshot({
    required String deviceId,
    required String deviceName,
    Set<String>? folderFilter,
  });

  FavoritesSyncMergeResult applySnapshot(
    FavoritesSyncSnapshot remote, {
    required bool overwriteFolders,
    Set<String>? folderFilter,
    bool updateExistingMetadata = true,
  });
}

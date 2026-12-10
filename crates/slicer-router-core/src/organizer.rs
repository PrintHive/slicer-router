use std::path::{Path, PathBuf};
use std::time::SystemTime;

use serde::{Deserialize, Serialize};

/// The user's choice about organizing downloaded projects.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", rename_all = "snake_case")]
pub enum OrganizerPreference {
    #[default]
    NeverAsked,
    Off,
    Enabled {
        destination: OrganizerDestination,
    },
}

/// An absolute destination path that can be saved in the JSON config.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(try_from = "PathBuf")]
pub struct OrganizerDestination(PathBuf);

impl OrganizerDestination {
    pub fn as_path(&self) -> &Path {
        &self.0
    }
}

#[derive(Debug, thiserror::Error)]
#[error("the destination must be an absolute path representable in JSON without NUL characters")]
pub struct InvalidOrganizerDestination;

impl TryFrom<PathBuf> for OrganizerDestination {
    type Error = InvalidOrganizerDestination;

    fn try_from(path: PathBuf) -> Result<Self, Self::Error> {
        if path.is_absolute() && path.to_str().is_some_and(|s| !s.contains('\0')) {
            Ok(Self(path))
        } else {
            Err(InvalidOrganizerDestination)
        }
    }
}

/// A download and the identity observed before attempting to move it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DownloadCandidate {
    pub source: PathBuf,
    pub observed_identity: ObservedFileIdentity,
}

/// The filesystem identity and metadata observed at the same instant.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ObservedFileIdentity {
    pub volume_id: u64,
    pub file_id: u128,
    pub len: u64,
    pub modified: SystemTime,
}

/// The paths that remain after an attempt to organize a project.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MoveOutcome {
    Moved {
        destination: PathBuf,
    },
    SourceRetained {
        source: PathBuf,
        reason: String,
    },
    BothPresent {
        source: PathBuf,
        destination: PathBuf,
        reason: String,
    },
}

import re
import sys
from pathlib import Path


path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
original = '    const-string v0, "clips_viewer_clips_tab"'
if source.count(original) != 1:
    raise ValueError("Unexpected ReelsSwiping.viewerCreated implementation")
source = source.replace(
    original,
    '    const-string v0, "clips_viewer_friends_lane_reels_tab"\n'
    '    invoke-virtual {v0, p1}, Ljava/lang/String;->equals(Ljava/lang/Object;)Z\n'
    '    move-result v0\n'
    '    if-nez v0, :friend_lane\n'
    '    const-string v0, "clips_viewer_friends_lane"\n'
    '    invoke-virtual {v0, p1}, Ljava/lang/String;->equals(Ljava/lang/Object;)Z\n'
    '    move-result v0\n'
    '    if-eqz v0, :cond_f\n'
    '    :friend_lane\n'
    '    const/4 p1, 0x1',
)
comparison = (
    "\n\n    invoke-static {p1, v0}, "
    "Lapp/reseam/kotlin/reseam_patches/jvm/internal/Intrinsics;->areEqual(Ljava/lang/Object;Ljava/lang/Object;)Z"
    "\n\n    move-result p1\n\n    if-eqz p1, :cond_f"
)
if source.count(comparison) != 1:
    raise ValueError("Unexpected viewer source comparison")
source = source.replace("    const/4 p1, 0x1" + comparison, "")
source, count = re.subn(
    r"(?ms)(\.method public static final locked\(Landroid/view/View;\)Z\n    \.registers 3\n).*?(?=    new-instance v0,)",
    r"\1\n",
    source,
)
if count != 1:
    raise ValueError("Unexpected ReelsSwiping.locked implementation")
path.write_text(source, encoding="utf-8")

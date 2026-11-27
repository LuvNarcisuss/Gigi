"""Render the versioned agreements from the adjacent English text sources."""
from pathlib import Path
from reportlab.lib.colors import HexColor
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer
from xml.sax.saxutils import escape

source = Path(__file__).resolve().parent
destination = source.parents[1] / "Gigi" / "Resources"
for name in ("TermsOfUse", "PrivacyPolicy"):
    sections = (source / (name + ".txt")).read_text().strip().split("\n\n")
    title, date = sections[0].splitlines()
    document = SimpleDocTemplate(str(destination / (name + ".pdf")), pagesize=(210 * mm, 297 * mm),
                                 leftMargin=48, rightMargin=48, topMargin=42, bottomMargin=42,
                                 title=title, author="Gigi", invariant=True)
    def paragraph(value, size, leading, color="#14251F", bold=False):
        style = ParagraphStyle("agreement", fontName="Helvetica-Bold" if bold else "Helvetica",
                               fontSize=size, leading=leading, textColor=HexColor(color))
        return Paragraph(escape(value), style)
    story = [paragraph("GIGI", 13, 18, "#17764F", True), Spacer(1, 6),
             paragraph(title, 32, 38, bold=True), Spacer(1, 4),
             paragraph(date, 10, 15, "#495852"), Spacer(1, 15)]
    for section in sections[1:]:
        heading, *lines = section.splitlines()
        story.append(paragraph(heading, 13, 18, bold=True))
        for line in lines:
            story.append(paragraph(line, 10.5, 15.2))
        story.append(Spacer(1, 12))
    document.build(story)

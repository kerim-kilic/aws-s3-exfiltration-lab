data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "instance" {
  name               = "${var.name}-instance"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

# Session Manager, as a way in. The checks themselves don't need it.
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# The instance's own permissions reach only its own bucket. The uploads to the other account's buckets need none:
# the presigned URLs carry that account's permission.
data "aws_iam_policy_document" "instance" {
  statement {
    sid       = "WriteOwnBucket"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.yours.arn}/*"]
  }

  statement {
    sid       = "ReadTheirUrls"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${var.their_urls_parameter}"]
  }
}

resource "aws_iam_role_policy" "instance" {
  name   = "lab"
  role   = aws_iam_role.instance.id
  policy = data.aws_iam_policy_document.instance.json
}

resource "aws_iam_instance_profile" "instance" {
  name = "${var.name}-instance"
  role = aws_iam_role.instance.name
}

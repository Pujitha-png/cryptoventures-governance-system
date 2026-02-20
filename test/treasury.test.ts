import { expect } from "chai";
import { ethers, network } from "hardhat";

async function moveTime(seconds: number) {
  await network.provider.send("evm_increaseTime", [seconds]);
  await network.provider.send("evm_mine");
}

describe("DAOGovernance - treasury management", function () {
  async function fixture() {
    const [admin, alice, recipient] = await ethers.getSigners();
    const Governance = await ethers.getContractFactory("DAOGovernance");
    const gov = await Governance.deploy(5, 300, 1_000_000_000, 86400, ethers.parseEther("2"));
    await gov.waitForDeployment();

    await gov.connect(admin).deposit({ value: ethers.parseEther("100") });
    await gov.connect(alice).deposit({ value: ethers.parseEther("100") });

    return { gov, admin, alice, recipient };
  }

  it("enforces per-bucket allocation limits at proposal creation", async function () {
    const { gov, admin, recipient } = await fixture();
    const highBucket = await gov.getAvailableInBucket(0);

    await expect(gov.connect(admin).propose(0, recipient.address, highBucket + 1n, "too large")).to.be.reverted;
  });

  it("uses faster/lower-threshold operational path for small expenses", async function () {
    const { gov, admin, alice, recipient } = await fixture();
    await gov.connect(admin).propose(2, recipient.address, ethers.parseEther("1"), "small ops");

    await moveTime(8);
    await gov.connect(admin).castVote(1, 1);
    await moveTime(360);

    expect(await gov.getProposalState(1)).to.equal(3);
    await gov.queue(1);
    const proposal = await gov.getProposal(1);
    const now = (await ethers.provider.getBlock("latest"))!.timestamp;
    expect(Number(proposal.eta) - now).to.be.lessThanOrEqual(12 * 3600 + 5);

    await moveTime(12 * 3600 + 10);
    await gov.execute(1);
    expect(await gov.getProposalState(1)).to.equal(5);

    await gov.connect(alice).propose(2, recipient.address, ethers.parseEther("1"), "small ops 2");
  });

  it("prevents over-allocation by reserving bucket on queue", async function () {
    const { gov, admin, alice, recipient } = await fixture();
    await gov.connect(admin).propose(1, recipient.address, ethers.parseEther("60"), "exp grant one");
    await gov.connect(alice).propose(1, recipient.address, ethers.parseEther("60"), "exp grant two");
    await moveTime(8);
    await gov.connect(admin).castVote(1, 1);
    await gov.connect(alice).castVote(1, 1);
    await gov.connect(admin).castVote(2, 1);
    await gov.connect(alice).castVote(2, 1);
    await moveTime(350);
    await gov.queue(1);
    await expect(gov.queue(2)).to.be.reverted;
  });
});